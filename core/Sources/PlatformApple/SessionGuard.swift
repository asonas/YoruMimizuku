import Foundation
import BlueskyCore

#if os(macOS)
import AppKit

/// A token answer holds the only usable refresh token, so requests must not start
/// when it could be lost. Blocking the handler delays sleep (up to 30 seconds on
/// macOS) or exit until outstanding answers can be saved.
@MainActor
public final class SessionGuard: NSObject {
    /// Posted on the injected app center once per wake, when renewals may start again.
    public static let didWake = Notification.Name("yoru.sessionGuardDidWake")

    private let gate: RefreshGate
    private let app: NotificationCenter
    private let sleepLimit: TimeInterval
    private let quitLimit: TimeInterval
    private var isAsleep = false
    private var waitedToQuit = false

    /// Whether a token request is out, so that quitting now would lose its answer.
    public var awaitsAnswer: Bool { !gate.waitForAnswers(upTo: 0) }

    /// Starts no more renewals and waits without blocking windows until outstanding
    /// answers are saved or the limit passes. Call before settling editable drafts.
    public func prepareToQuit() async {
        gate.hold(.quit)
        let gate = self.gate
        let limit = quitLimit
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().async {
                gate.waitForAnswers(upTo: limit)
                continuation.resume()
            }
        }
        waitedToQuit = true
    }

    /// The user chose to keep editing: renewals may start again.
    public func cancelQuit() {
        waitedToQuit = false
        gate.release(.quit)
    }

    public init(gate: RefreshGate,
                workspace: NotificationCenter = NSWorkspace.shared.notificationCenter,
                app: NotificationCenter = .default,
                sleepLimit: TimeInterval = 10, quitLimit: TimeInterval = 5) {
        self.gate = gate
        self.app = app
        self.sleepLimit = sleepLimit
        self.quitLimit = quitLimit
        super.init()
        workspace.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(woke), name: NSWorkspace.didWakeNotification, object: nil)
        // A missed wake notice would otherwise stop renewals for good.
        workspace.addObserver(self, selector: #selector(woke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        app.addObserver(self, selector: #selector(willTerminate), name: NSApplication.willTerminateNotification, object: nil)
    }

    @objc private func willSleep(_ notification: Notification) {
        isAsleep = true
        gate.hold(.sleep)
        gate.waitForAnswers(upTo: sleepLimit)
    }

    @objc private func woke(_ notification: Notification) {
        guard isAsleep else { return }
        isAsleep = false
        gate.release(.sleep)
        app.post(name: Self.didWake, object: nil)
    }

    @objc private func willTerminate(_ notification: Notification) {
        // Every way of quitting reaches here after drafts are settled; it cannot be cancelled.
        gate.hold(.quit)
        gate.waitForAnswers(upTo: waitedToQuit ? 0 : quitLimit)
    }
}
#elseif os(iOS)
import UIKit

/// A token answer holds the only usable refresh token, so requests must not start
/// when suspension could lose it. Background time lets outstanding answers be saved.
@MainActor
public final class SessionGuard: NSObject {
    private let gate: RefreshGate
    private let limit: TimeInterval
    private let finish: @MainActor (@escaping @Sendable () -> Void) -> Void

    public init(gate: RefreshGate, center: NotificationCenter = .default, limit: TimeInterval = 20,
                finishInBackground: @escaping @MainActor (_ work: @escaping @Sendable () -> Void) -> Void = SessionGuard.finishInBackground) {
        self.gate = gate
        self.limit = limit
        self.finish = finishInBackground
        super.init()
        center.addObserver(self, selector: #selector(enteredBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(enteredForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    @objc private func enteredBackground(_ notification: Notification) {
        gate.hold(.background)
        let gate = self.gate
        let limit = self.limit
        if !gate.waitForAnswers(upTo: 0) {
            finish { gate.waitForAnswers(upTo: limit) }
        }
    }

    @objc private func enteredForeground(_ notification: Notification) {
        gate.release(.background)
    }

    /// Expiration and completion can race; main-actor ownership ends the task once.
    public static func finishInBackground(_ work: @escaping @Sendable () -> Void) {
        let task = BackgroundTask()
        task.identifier = UIApplication.shared.beginBackgroundTask {
            task.end()
        }
        DispatchQueue.global().async {
            work()
            Task { @MainActor in task.end() }
        }
    }

    @MainActor private final class BackgroundTask {
        var identifier: UIBackgroundTaskIdentifier = .invalid

        func end() {
            guard identifier != .invalid else { return }
            let identifier = self.identifier
            self.identifier = .invalid
            UIApplication.shared.endBackgroundTask(identifier)
        }
    }
}
#endif
