import Foundation
import XCTest
@testable import BlueskyCore

final class UnreliableStorage: SecureStorage, @unchecked Sendable {
    enum Failure: Error { case unavailable }
    private let lock = NSLock()
    private var items: [String: Data] = [:]
    private var badWrites = false
    private var badRemoves = false
    private var badReads: Set<String> = []
    private var beforeReads: [String: @Sendable () -> Void] = [:]
    private var blocked: RenewalSignal?
    private var entered: RenewalSignal?
    private var nextWriteOnly = false
    private var attempts = 0
    private var records: [PersistedAccount] = []

    var writeAttempts: Int { lock.withLock { attempts } }
    var writtenRecords: [PersistedAccount] { lock.withLock { records } }
    func failWrites(_ fail: Bool = true) { lock.withLock { badWrites = fail } }
    func failRemoves(_ fail: Bool = true) { lock.withLock { badRemoves = fail } }
    func beforeNextRead(of key: String, _ action: @escaping @Sendable () -> Void) {
        lock.withLock { beforeReads[key] = action }
    }
    func failReads(for key: String, _ fail: Bool = true) {
        lock.withLock {
            if fail { badReads.insert(key) } else { badReads.remove(key) }
        }
    }
    func blockWrites(until release: RenewalSignal, entered: RenewalSignal) {
        lock.withLock { blocked = release; self.entered = entered; nextWriteOnly = false }
    }
    func blockNextWrite(until release: RenewalSignal, entered: RenewalSignal) {
        lock.withLock { blocked = release; self.entered = entered; nextWriteOnly = true }
    }
    func set(_ data: Data, for key: String) throws {
        let block = lock.withLock { () -> (RenewalSignal?, RenewalSignal?) in
            attempts += 1
            guard key.hasPrefix("account.") else { return (nil, nil) }
            let block = (blocked, entered)
            if nextWriteOnly {
                blocked = nil
                entered = nil
                nextWriteOnly = false
            }
            return block
        }
        block.1?.signal()
        if let release = block.0, !release.wait(upTo: 30) { throw Failure.unavailable }
        try lock.withLock {
            if badWrites { throw Failure.unavailable }
            items[key] = data
            if key.hasPrefix("account."), let record = try? JSONDecoder().decode(PersistedAccount.self, from: data) {
                records.append(record)
            }
        }
    }
    func data(for key: String) throws -> Data? {
        let action = lock.withLock { beforeReads.removeValue(forKey: key) }
        action?()
        return try lock.withLock {
            if badReads.contains(key) { throw Failure.unavailable }
            return items[key]
        }
    }
    func remove(for key: String) throws {
        try lock.withLock {
            if badRemoves { throw Failure.unavailable }
            items.removeValue(forKey: key)
        }
    }
}

final class RenewalClock: @unchecked Sendable {
    private let lock = NSLock()
    private var waits: [(Duration, CheckedContinuation<Void, Never>)] = []
    private var requested: [Duration] = []
    private var finished = false
    var durations: [Duration] { lock.withLock { requested } }
    var pending: Int { lock.withLock { waits.count } }

    func wait(_ duration: Duration) async {
        await withCheckedContinuation { continuation in
            let done = lock.withLock {
                if finished { return true }
                requested.append(duration)
                waits.append((duration, continuation))
                return false
            }
            if done { continuation.resume() }
        }
    }

    func tick() async throws {
        try await eventually { self.pending > 0 }
        let continuation = lock.withLock { waits.removeFirst().1 }
        continuation.resume()
    }

    func finish() {
        let pending = lock.withLock {
            finished = true
            let pending = waits
            waits.removeAll()
            return pending
        }
        for (_, continuation) in pending { continuation.resume() }
    }
}

func eventually(_ check: @escaping @Sendable () -> Bool) async throws {
    let deadline = Date().addingTimeInterval(10)
    while !check() {
        guard Date() < deadline else { throw URLError(.timedOut) }
        await Task.yield()
    }
}

final class UnsavedWorld: @unchecked Sendable {
    let storage = UnreliableStorage()
    let clock = RenewalClock()
    let events = SessionEventRecorder()
    let requests = RenewalCount()
    let store: AccountStore
    let manager: AccountManager
    static let did = "did:plc:x"

    init() throws {
        store = AccountStore(storage: storage)
        manager = AccountManager(store: store, wait: clock.wait, onEvent: events.record)
        try signIn()
    }

    @discardableResult
    func signIn(did: String = did, token: String = "R0") throws -> PersistedAccount {
        try manager.add(loginResult: OAuthLoginResult(did: did, pds: URL(string: "https://pds.example")!,
            authorizationServerIssuer: "https://issuer.example", tokens: Self.tokens(token, did: did)),
            handle: nil, dpopPrivateKeyRaw: Data([1]))
    }

    static func tokens(_ refresh: String?, did: String = did, access: String? = nil) -> TokenResponse {
        var object = ["access_token": access ?? "A\(refresh ?? "nil")", "token_type": "DPoP", "sub": did]
        object["scope"] = "S\(refresh ?? "nil")"
        object["refresh_token"] = refresh
        return try! JSONDecoder().decode(TokenResponse.self, from: JSONSerialization.data(withJSONObject: object))
    }

    func renew(_ used: String = "R0", to next: String? = "R1", did: String = did) async throws {
        let requests = self.requests
        let request = Task.detached { [manager] in
            try await manager.refreshGate.refresh(using: used) {
                requests.increment()
                return Self.tokens(next, did: did)
            }
        }
        _ = try await request.renewalValue()
    }

    func failRenewal() async throws {
        storage.failWrites()
        try await renew()
    }

    func finish() {
        for renewal in manager.unsavedRenewals.snapshot().renewals {
            manager.unsavedRenewals.logOut(renewal.did)
        }
        clock.finish()
    }
}
