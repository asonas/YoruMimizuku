import Foundation

/// High-level account management over an `AccountStore`: add a freshly logged-in
/// account (becomes current), list, switch, remove, and read the current account.
/// Token refresh and its scheduling are out of scope for this layer.
public struct AccountManager: Sendable {
    private let store: AccountStore
    /// Shared across every service so concurrent pollers coalesce their token
    /// refreshes instead of racing to consume the same single-use refresh token.
    public let refreshGate: RefreshGate
    /// Keeps issued tokens until storage accepts them or their session is replaced.
    public let unsavedRenewals: UnsavedRenewals
    /// Switching accounts must not wait for a token write that never returns.
    private let indexWrites = NSRecursiveLock()
    private let now: @Sendable () -> Date

    /// Without a `refreshGate`, the manager makes one that saves each renewal as
    /// it happens, so the issued tokens are stored even if the request that
    /// renewed fails afterwards.
    public init(store: AccountStore, refreshGate: RefreshGate? = nil,
                now: @escaping @Sendable () -> Date = { Date() },
                wait: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) },
                onEvent: (@Sendable (SessionEvent) -> Void)? = nil) {
        let unsaved = UnsavedRenewals(store: store, wait: wait, onEvent: onEvent)
        self.store = store
        self.unsavedRenewals = unsaved
        self.now = now
        self.refreshGate = refreshGate ?? RefreshGate(onRenewed: { used, issued in
            unsaved.save(using: used, issued: issued)
        }, onEnded: { token, reason in
            let days: Int? = {
                let snapshot = unsaved.snapshot()
                guard let dids = try? store.index().dids else { return nil }
                for did in dids {
                    guard let account = snapshot.applying(to: try? store.account(did: did)), account.refreshToken == token else { continue }
                    guard let signedInAt = account.signedInAt else { return nil }
                    let elapsed = now().timeIntervalSince(signedInAt)
                    guard elapsed >= 0, elapsed < Double(Int.max) else { return nil }
                    return Int(elapsed) / 86400
                }
                return nil
            }()
            onEvent?(.ended(reason, daysSinceSignIn: days))
        })
    }

    /// Persist a login result (with its DPoP key) and make it the current account.
    @discardableResult
    public func add(
        loginResult: OAuthLoginResult,
        handle: String?,
        dpopPrivateKeyRaw: Data
    ) throws -> PersistedAccount {
        unsavedRenewals.writes.lock()
        defer { unsavedRenewals.writes.unlock() }
        indexWrites.lock()
        defer { indexWrites.unlock() }
        let account = PersistedAccount(
            loginResult: loginResult, handle: handle, dpopPrivateKeyRaw: dpopPrivateKeyRaw, signedInAt: now()
        )
        try store.save(account)
        try store.setCurrent(did: account.did)
        unsavedRenewals.signedIn(account.did)
        return account
    }

    /// Save tokens a renewal issued for `did` and return the stored account.
    /// `session` is the DPoP key the renewing request signed with: tokens from a
    /// session replaced by a later sign-in are dropped. A refresh token the
    /// shared `refreshGate` has already used is dropped too, so a request that
    /// renewed earlier but reports late cannot bring back a token the server has
    /// invalidated. A nil `refreshToken` or `scope` keeps the stored one.
    /// Tokens already saved or kept for retry return without waiting for a write.
    /// Writes nothing for a logged-out account. Throws `unknownAccount` if the record is missing.
    @discardableResult
    public func updateTokens(
        did: String,
        session: Data,
        accessToken: String,
        refreshToken: String?,
        scope: String?
    ) throws -> PersistedAccount {
        if unsavedRenewals.isLoggedOut(did) {
            guard let account = try store.account(did: did) else { throw AccountError.unknownAccount(did) }
            return account
        }
        if let account = try account(did: did), account.dpopPrivateKeyRaw == session,
           account.accessToken == accessToken,
           refreshToken == nil || account.refreshToken == refreshToken,
           scope == nil || account.scope == scope {
            return account
        }
        unsavedRenewals.writes.lock()
        defer { unsavedRenewals.writes.unlock() }
        if unsavedRenewals.isLoggedOut(did) {
            guard let account = try store.account(did: did) else { throw AccountError.unknownAccount(did) }
            return account
        }
        guard var account = try store.account(did: did) else {
            throw AccountError.unknownAccount(did)
        }
        guard account.dpopPrivateKeyRaw == session else { return account }
        if let refreshToken, refreshGate.hasUsed(refreshToken) { return account }
        account.accessToken = accessToken
        if let refreshToken { account.refreshToken = refreshToken }
        if let scope { account.scope = scope }
        try store.save(account)
        return account
    }

    /// The current account, or nil if none is selected.
    public func current() throws -> PersistedAccount? {
        let snapshot = unsavedRenewals.snapshot()
        guard let did = try store.index().currentDID else { return nil }
        return snapshot.applying(to: try store.account(did: did))
    }

    /// Return the credentials for the account being displayed in a specific window.
    public func account(did: String) throws -> PersistedAccount? {
        let snapshot = unsavedRenewals.snapshot()
        return snapshot.applying(to: try store.account(did: did))
    }

    /// All known account DIDs, in insertion order.
    public func allDIDs() throws -> [String] {
        try store.index().dids
    }

    /// Lightweight account list for an account-switcher UI: each known account's
    /// DID and handle, in insertion order, without exposing tokens or the DPoP key.
    public func summaries() throws -> [AccountSummary] {
        try allDIDs().compactMap { did in
            try store.account(did: did).map { AccountSummary(did: $0.did, handle: $0.handle) }
        }
    }

    /// Switch the current account. Throws `unknownAccount` if the DID is unknown.
    public func switchTo(did: String) throws {
        indexWrites.lock()
        defer { indexWrites.unlock() }
        try store.setCurrent(did: did)
    }

    /// Remove an account; clears current if it pointed at the removed account.
    public func remove(did: String) throws {
        unsavedRenewals.writes.lock()
        defer { unsavedRenewals.writes.unlock() }
        indexWrites.lock()
        defer { indexWrites.unlock() }
        unsavedRenewals.logOut(did)
        try store.remove(did: did)
    }

    /// Remove `did`, then make the first remaining account current and return its
    /// DID, or nil when none remain. Centralizes the "log out / drop a dead session
    /// and fall through to the next account" flow so the UI and the session-expiry
    /// handler share one implementation.
    @discardableResult
    public func removeAndAdvance(did: String) throws -> String? {
        unsavedRenewals.writes.lock()
        defer { unsavedRenewals.writes.unlock() }
        indexWrites.lock()
        defer { indexWrites.unlock() }
        try remove(did: did)
        guard let next = try allDIDs().first else { return nil }
        try switchTo(did: next)
        return next
    }
}

/// A single account reduced to what an account-switcher menu needs: the DID and
/// the handle. Carries no tokens or key material.
public struct AccountSummary: Equatable, Sendable {
    public let did: String
    public let handle: String?

    public init(did: String, handle: String?) {
        self.did = did
        self.handle = handle
    }
}
