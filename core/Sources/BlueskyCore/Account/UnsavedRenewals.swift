import Foundation

/// Retains single-use token answers so storage failures do not lose the session.
public final class UnsavedRenewals: @unchecked Sendable {
    public static let retryInterval: Duration = .seconds(30)

    struct Renewal: Sendable {
        var did: String
        /// Every used token the stored record may still hold.
        var replaces: Set<String>
        var accessToken: String
        var refreshToken: String
        var scope: String?
    }

    struct Snapshot: Sendable {
        let renewals: [Renewal]
        let loggedOut: Set<String>

        func applying(to stored: PersistedAccount?) -> PersistedAccount? {
            guard var account = stored, !loggedOut.contains(account.did) else { return stored }
            if let token = account.refreshToken,
               let renewal = renewals.first(where: { $0.replaces.contains(token) }) {
                account.accessToken = renewal.accessToken
                account.refreshToken = renewal.refreshToken
                if let scope = renewal.scope { account.scope = scope }
            }
            return account
        }
    }

    private final class Attempt: @unchecked Sendable {
        let group = DispatchGroup()
        init() { group.enter() }
    }

    /// Take before state; nothing read by the main thread may wait for this lock.
    let writes = NSRecursiveLock()
    /// Held briefly, after writes when both are needed; never across I/O or callbacks.
    private let state = NSLock()
    private let store: AccountStore
    private let onEvent: (@Sendable (SessionEvent) -> Void)?
    private let wait: @Sendable (Duration) async -> Void
    private let queue = DispatchQueue(label: "yoru.unsavedRenewals", qos: .userInitiated)
    private var renewals: [String: Renewal] = [:]
    private var loggedOut: Set<String> = []
    private var queued: Attempt?
    private var loopRuns = false
    private var writing = false

    init(store: AccountStore, wait: @escaping @Sendable (Duration) async -> Void,
         onEvent: (@Sendable (SessionEvent) -> Void)?) {
        self.store = store
        self.wait = wait
        self.onEvent = onEvent
    }

    public var isEmpty: Bool { state.withLock { renewals.isEmpty } }
    public var isWriting: Bool { state.withLock { writing } }

    /// Take before reading storage so a concurrent save cannot expose used tokens.
    func snapshot() -> Snapshot {
        state.withLock { Snapshot(renewals: Array(renewals.values), loggedOut: loggedOut) }
    }

    func isLoggedOut(_ did: String) -> Bool { state.withLock { loggedOut.contains(did) } }

    /// The mark survives a failed deletion so the remaining record cannot receive renewals.
    func logOut(_ did: String) {
        state.withLock {
            loggedOut.insert(did)
            renewals = renewals.filter { $0.value.did != did }
        }
    }

    func signedIn(_ did: String) {
        state.withLock {
            loggedOut.remove(did)
            renewals = renewals.filter { $0.value.did != did }
        }
    }

    func save(using used: String, issued: TokenResponse) {
        var event: SessionEvent?
        var startLoop = false
        writes.withLock {
            state.withLock { writing = true }
            defer { state.withLock { writing = false } }
            let earlier = state.withLock { renewals[used] }
            var renewal = Renewal(did: earlier?.did ?? issued.sub,
                replaces: (earlier?.replaces ?? []).union([used]), accessToken: issued.accessToken,
                refreshToken: issued.refreshToken ?? used, scope: issued.scope ?? earlier?.scope)
            let result = write(&renewal)
            state.withLock {
                renewals.removeValue(forKey: used)
                switch result {
                case .saved:
                    if earlier != nil { event = .renewalSaved }
                case .failed:
                    renewals[renewal.refreshToken] = renewal
                    event = .renewalNotSaved
                    if !loopRuns { loopRuns = true; startLoop = true }
                case .obsolete: break
                }
            }
        }
        if let event { onEvent?(event) }
        if startLoop { startPeriodicLoop() }
    }

    private enum WriteResult { case saved, failed, obsolete }

    /// Compare first so a newer session or rotation is never overwritten.
    private func write(_ renewal: inout Renewal) -> WriteResult {
        if isLoggedOut(renewal.did) { return .obsolete }
        do {
            var unreadable = false
            for did in try store.index().dids {
                if isLoggedOut(did) { continue }
                let stored: PersistedAccount?
                do { stored = try store.account(did: did) }
                catch { unreadable = true; continue }
                guard var account = stored else { continue }
                if account.refreshToken == renewal.refreshToken && account.accessToken == renewal.accessToken {
                    return .saved
                }
                guard let token = account.refreshToken, renewal.replaces.contains(token) else { continue }
                renewal.did = did
                account.accessToken = renewal.accessToken
                account.refreshToken = renewal.refreshToken
                if let scope = renewal.scope { account.scope = scope }
                try store.save(account)
                return .saved
            }
            return unreadable ? .failed : .obsolete
        } catch { return .failed }
    }

    public func retry() { _ = enqueue() }

    @discardableResult
    public func retry(upTo limit: TimeInterval) -> Bool {
        if let attempt = enqueue() { _ = attempt.group.wait(timeout: .now() + max(0, limit)) }
        return isEmpty
    }

    private func enqueue() -> Attempt? {
        state.withLock { enqueueLocked() }
    }

    private func enqueueLocked() -> Attempt? {
        guard !renewals.isEmpty else { return nil }
        if let queued { return queued }
        let attempt = Attempt()
        queued = attempt
        queue.async { [self] in
            state.withLock { queued = nil }
            attemptSaving()
            attempt.group.leave()
        }
        return attempt
    }

    private func attemptSaving() {
        var events: [SessionEvent] = []
        writes.withLock {
            state.withLock { writing = true }
            defer { state.withLock { writing = false } }
            let pending = state.withLock { Array(renewals.values) }
            for var renewal in pending {
                let result = write(&renewal)
                state.withLock {
                    switch result {
                    case .saved:
                        renewals.removeValue(forKey: renewal.refreshToken)
                        events.append(.renewalSaved)
                    case .obsolete: renewals.removeValue(forKey: renewal.refreshToken)
                    case .failed: renewals[renewal.refreshToken] = renewal
                    }
                }
            }
        }
        for event in events { onEvent?(event) }
    }

    private func startPeriodicLoop() {
        let wait = self.wait
        Task { [weak self] in
            while true {
                await wait(Self.retryInterval)
                guard let attempt = self?.periodicAttempt() else { return }
                await withCheckedContinuation { continuation in
                    attempt.group.notify(queue: .global()) { continuation.resume() }
                }
            }
        }
    }

    private func periodicAttempt() -> Attempt? {
        state.withLock {
            if renewals.isEmpty { loopRuns = false; return nil }
            return enqueueLocked()
        }
    }
}
