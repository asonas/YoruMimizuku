import Foundation
import XCTest

/// Bounded handshakes keep a broken renewal from hanging the test runner.
final class RenewalSignal: @unchecked Sendable {
    private let condition = NSCondition()
    private var signalled = false

    func signal() {
        condition.withLock {
            signalled = true
            condition.broadcast()
        }
    }

    @discardableResult
    func wait(upTo limit: TimeInterval = 2) -> Bool {
        let deadline = Date().addingTimeInterval(limit)
        return condition.withLock {
            while !signalled {
                if !condition.wait(until: deadline) { return signalled }
            }
            return true
        }
    }

    func waitAsync() async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async { continuation.resume(returning: self.wait()) }
        }
    }
}

final class RenewalCount: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func increment() { lock.withLock { count += 1 } }
    var value: Int { lock.withLock { count } }
}

extension Task where Success: Sendable, Failure == Error {
    func renewalValue() async throws -> Success {
        let completed = RenewalSignal()
        Task<Void, Never>.detached {
            _ = await self.result
            completed.signal()
        }
        guard await completed.waitAsync() else { throw URLError(.timedOut) }
        return try await value
    }
}
