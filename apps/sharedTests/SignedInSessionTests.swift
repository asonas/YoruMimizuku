import PlatformApple
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import SwiftUI
import XCTest

@MainActor
final class SignedInSessionTests: XCTestCase {
    func testSameDIDReloginRunsLoadAgain() async throws {
        let model = SessionModel()
        let window = host(model)
        defer { dismiss(window) }
        try await waitUntil { model.loads.count == 1 }

        model.generation += 1
        try await waitUntil { model.loads.count == 2 }
        XCTAssertEqual(model.loads, [
            SignedInSession(did: "did:example:a", generation: 0),
            SignedInSession(did: "did:example:a", generation: 1),
        ])
    }

    func testSwitchingDIDRunsLoadAgain() async throws {
        let model = SessionModel()
        let window = host(model)
        defer { dismiss(window) }
        try await waitUntil { model.loads.count == 1 }

        model.did = "did:example:b"
        try await waitUntil { model.loads.count == 2 }
        XCTAssertEqual(model.loads, [
            SignedInSession(did: "did:example:a", generation: 0),
            SignedInSession(did: "did:example:b", generation: 0),
        ])
    }

    func testUnrelatedRenderDoesNotRunLoadAgain() async throws {
        let model = SessionModel()
        let window = host(model)
        defer { dismiss(window) }
        try await waitUntil { model.loads.count == 1 }

        model.unrelated += 1
        try await waitUntil { model.renderedUnrelated == 1 }
        let extraLoad = expectation(description: "Unrelated render must not restart the load")
        extraLoad.isInverted = true
        model.onLoad = { extraLoad.fulfill() }
        await fulfillment(of: [extraLoad], timeout: 0.3)
        XCTAssertEqual(model.loads.count, 1)
    }

    func testCancelledSameDIDLoadCannotOverwriteNewResult() async throws {
        let model = SessionModel()
        model.holdFirstLoad = true
        let window = host(model)
        defer {
            model.pending?.resume(returning: -1)
            dismiss(window)
        }
        try await waitUntil { model.pending != nil }
        model.generation += 1
        try await waitUntil { model.applied == [1] }
        let held = model.pending
        model.pending = nil
        held?.resume(returning: 0)
        try await waitUntil { model.firstLoadFinished }
        // A main-actor barrier runs after the resumed load and its caller return.
        await Task.yield()
        XCTAssertEqual(model.applied, [1])
    }

    #if canImport(UIKit)
    private func host(_ model: SessionModel) -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 100))
        window.rootViewController = UIHostingController(rootView: SessionView(model: model))
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        window.rootViewController?.view.layoutIfNeeded()
        return window
    }

    private func dismiss(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
    }
    #else
    private func host(_ model: SessionModel) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: -10000, y: -10000, width: 200, height: 100),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SessionView(model: model))
        window.orderFront(nil)
        return window
    }

    private func dismiss(_ window: NSWindow) { window.close() }
    #endif

    private func waitUntil(
        timeout: Duration = .seconds(2),
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: @MainActor () -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !condition() {
            guard clock.now < deadline else {
                XCTFail("Timed out waiting for hosted view", file: file, line: line)
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}

@MainActor
private final class SessionModel: ObservableObject {
    @Published var did = "did:example:a"
    @Published var generation = 0
    @Published var unrelated = 0
    var renderedUnrelated = 0
    var loads: [SignedInSession] = []
    var onLoad: (() -> Void)?
    var holdFirstLoad = false
    var pending: CheckedContinuation<Int, Never>?
    var firstLoadFinished = false
    var applied: [Int] = []

    func load(_ session: SignedInSession) async -> Int {
        loads.append(session)
        onLoad?()
        if holdFirstLoad && session.generation == 0 {
            let value = await withCheckedContinuation { pending = $0 }
            firstLoadFinished = true
            return value
        }
        return session.generation
    }
}

@MainActor
private struct SessionView: View {
    @ObservedObject var model: SessionModel

    var body: some View {
        let session = SignedInSession(did: model.did, generation: model.generation)
        Text("Revision \(model.unrelated)")
            .signedInSession(session) {
                await model.load(session)
            } apply: { model.applied.append($0) }
            .onChange(of: model.unrelated) { _, value in
                model.renderedUnrelated = value
            }
    }
}
