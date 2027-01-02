import Foundation

/// Serializes and coalesces OAuth `refresh_token` renewals, keyed by the (single-use)
/// refresh token. atproto rotates the refresh token on every use and immediately
/// invalidates the previous one, so concurrent pollers that each refresh with the
/// same snapshot token would have all-but-one rejected with `invalid_grant`.
///
/// The gate collapses concurrent renewals for one token into a single network call
/// and remembers the result, so a straggler still holding the now-consumed token
/// reuses the freshly issued tokens instead of replaying the dead one. A shared
/// instance must be used across all services for cross-tab coalescing to work.
public actor RefreshGate {
    /// Why no token request may go out for now.
    public enum Hold: Hashable, Sendable { case sleep, quit, background }

    /// Replaying an evicted, consumed token would invalidate the session.
    public struct TokenAlreadyUsed: Error {}

    /// The token requests still unanswered, and the holds that keep new ones from
    /// starting. Behind a lock rather than the actor, so that a notification handler
    /// can hold renewals and wait for an answer before it returns.
    private final class Requests: @unchecked Sendable {
        private let condition = NSCondition()
        private var holds: Set<Hold> = []
        private var unanswered = 0
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func hold(_ reason: Hold) { condition.withLock { _ = holds.insert(reason) } }

        func release(_ reason: Hold) {
            let ready: [CheckedContinuation<Void, Never>] = condition.withLock {
                holds.remove(reason)
                guard holds.isEmpty else { return [] }
                let ready = waiting
                waiting.removeAll()
                return ready
            }
            for continuation in ready { continuation.resume() }
        }

        func untilAllowed() async {
            await withCheckedContinuation { continuation in
                let allowed = condition.withLock {
                    if holds.isEmpty { return true }
                    waiting.append(continuation)
                    return false
                }
                if allowed { continuation.resume() }
            }
        }

        func begin() -> Bool {
            condition.withLock {
                guard holds.isEmpty else { return false }
                unanswered += 1
                return true
            }
        }

        func end() {
            condition.withLock {
                unanswered -= 1
                condition.broadcast()
            }
        }

        func waitForAnswers(upTo limit: TimeInterval) -> Bool {
            let deadline = Date().addingTimeInterval(limit)
            return condition.withLock {
                while unanswered > 0 {
                    if !condition.wait(until: deadline) { return unanswered == 0 }
                }
                return true
            }
        }
    }

    private let requests = Requests()
    /// Refresh tokens a renewal has used, readable without awaiting the actor so
    /// a synchronous save can tell a consumed token from a current one.
    private final class UsedTokens: @unchecked Sendable {
        private let lock = NSLock()
        private var tokens: Set<String> = []
        func insert(_ token: String) { lock.lock(); tokens.insert(token); lock.unlock() }
        func contains(_ token: String) -> Bool { lock.lock(); defer { lock.unlock() }; return tokens.contains(token) }
    }

    private let used = UsedTokens()
    private let onRenewed: (@Sendable (_ usedRefreshToken: String, _ issued: TokenResponse) -> Void)?
    private let onEnded: (@Sendable (_ refreshToken: String, SessionEndReason) -> Void)?
    private var refused: Set<String> = []
    private var inFlight: [String: Task<TokenResponse, Error>] = [:]
    private var cache: [String: TokenResponse] = [:]
    private var order: [String] = []
    private let capacity: Int

    /// `onRenewed` hears each renewal once, as it completes and before any
    /// caller gets the result, with the refresh token it used.
    public init(
        capacity: Int = 8,
        onRenewed: (@Sendable (_ usedRefreshToken: String, _ issued: TokenResponse) -> Void)? = nil,
        onEnded: (@Sendable (_ refreshToken: String, SessionEndReason) -> Void)? = nil
    ) {
        self.capacity = capacity
        self.onRenewed = onRenewed
        self.onEnded = onEnded
    }

    /// Return renewed tokens for `refreshToken`, running `perform` at most once per
    /// token: a concurrent caller awaits the in-flight renewal, and a later caller
    /// reuses the cached result. Failures are not cached, so a genuinely dead token
    /// surfaces its error to every waiter and a fresh token can be tried later.
    public func refresh(
        using refreshToken: String,
        perform: @escaping @Sendable () async throws -> TokenResponse
    ) async throws -> TokenResponse {
        try await refresh(using: refreshToken, prepare: {}, send: { _ in try await perform() })
    }

    /// `prepare` fetches what the request needs and runs again if a hold arrived
    /// meanwhile, so a token only follows a fetch that just succeeded.
    /// `send` makes the token request.
    public func refresh<Prepared: Sendable>(
        using refreshToken: String,
        prepare: @escaping @Sendable () async throws -> Prepared,
        send: @escaping @Sendable (Prepared) async throws -> TokenResponse
    ) async throws -> TokenResponse {
        if let cached = cache[refreshToken] { return cached }
        if let task = inFlight[refreshToken] { return try await task.value }
        if used.contains(refreshToken) { throw TokenAlreadyUsed() }

        // Recorded inside the shared task, so a caller that joined it sees the
        // token as used (and the renewal reported) when it gets the result.
        let used = self.used
        let onRenewed = self.onRenewed
        let requests = self.requests
        let task = Task {
            var prepared: Prepared
            repeat {
                await requests.untilAllowed()
                prepared = try await prepare()
            } while !requests.begin()
            defer { requests.end() }
            let result: TokenResponse
            do {
                result = try await send(prepared)
            } catch {
                if let reason = SessionExpiry.reason(for: error), self.refused.insert(refreshToken).inserted {
                    self.onEnded?(refreshToken, reason)
                }
                throw error
            }
            if let next = result.refreshToken, next != refreshToken {
                used.insert(refreshToken)
            }
            onRenewed?(refreshToken, result)
            return result
        }
        inFlight[refreshToken] = task
        defer { inFlight[refreshToken] = nil }

        let result = try await task.value
        remember(refreshToken, result)
        return result
    }

    /// Whether a renewal through this gate has already used `refreshToken`. The
    /// server invalidates a refresh token once used, so such a token must never
    /// be saved again.
    public nonisolated func hasUsed(_ refreshToken: String) -> Bool {
        used.contains(refreshToken)
    }

    /// New renewals wait until every lifecycle hold has been released.
    public nonisolated func hold(_ reason: Hold) { requests.hold(reason) }

    public nonisolated func release(_ reason: Hold) { requests.release(reason) }

    /// An answer is complete only after its tokens have been reported for saving.
    @discardableResult
    public nonisolated func waitForAnswers(upTo limit: TimeInterval) -> Bool {
        requests.waitForAnswers(upTo: limit)
    }

    /// Shares one deadline between answers and saving, without delaying other accounts behind an answer.
    public nonisolated func settle(upTo limit: TimeInterval, saving unsaved: UnsavedRenewals?) {
        let start = ProcessInfo.processInfo.systemUptime
        if !waitForAnswers(upTo: 0) {
            unsaved?.retry()
            waitForAnswers(upTo: max(0, limit - (ProcessInfo.processInfo.systemUptime - start)))
        }
        unsaved?.retry(upTo: max(0, limit - (ProcessInfo.processInfo.systemUptime - start)))
    }

    private func remember(_ key: String, _ value: TokenResponse) {
        if cache[key] == nil { order.append(key) }
        cache[key] = value
        while order.count > capacity {
            cache.removeValue(forKey: order.removeFirst())
        }
    }
}
