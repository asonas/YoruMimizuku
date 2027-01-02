import Foundation
import BlueskyCore

final class SessionEventRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [SessionEvent] = []
    var events: [SessionEvent] { lock.withLock { recorded } }
    func record(_ event: SessionEvent) { lock.withLock { recorded.append(event) } }
}

final class SessionEventStorage: SecureStorage, @unchecked Sendable {
    enum Failure: Error { case unavailable }
    private let lock = NSLock()
    private var items: [String: Data] = [:]
    private var writeFailure = false
    private var readFailure: String?

    func failWrites() { lock.withLock { writeFailure = true } }
    func allowWrites() { lock.withLock { writeFailure = false } }
    func failReads(for key: String) { lock.withLock { readFailure = key } }
    func set(_ data: Data, for key: String) throws {
        try lock.withLock {
            if writeFailure { throw Failure.unavailable }
            items[key] = data
        }
    }
    func data(for key: String) throws -> Data? {
        try lock.withLock {
            if readFailure == key { throw Failure.unavailable }
            return items[key]
        }
    }
    func remove(for key: String) throws { lock.withLock { _ = items.removeValue(forKey: key) } }
}
