import AppKit
import Foundation
import YoruMimizukuKit
import PlatformApple

/// Takes over the quit Apple event that the Dock, log-out and Sparkle's
/// "Install and Restart" send.
///
/// AppKit cancels that event, and ignores `terminate`, while any window has a
/// sheet. Ending the sheets first does not help: SwiftUI attaches them again
/// before the next run-loop turn. So the windows are told not to block
/// termination, and `applicationShouldTerminate` waits for unanswered or unsaved
/// tokens while windows remain editable, then settles drafts before replying.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var quitGuard: QuitGuard?
    let accounts: GuardedAccounts
    var sessionGuard: SessionGuard
    var terminate: @MainActor () -> Void = { NSApp.terminate(nil) }
    var replyToTermination: @MainActor (NSApplication, Bool) -> Void = {
        $0.reply(toApplicationShouldTerminate: $1)
    }
    private var terminationPending = false

    override init() {
        let accounts = GuardedAccounts(storage: KeychainStorage(service: "as.ason.YoruMimizuku"))
        self.accounts = accounts
        self.sessionGuard = accounts.sessionGuard
        super.init()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !terminationPending else { return .terminateLater }
        guard sessionGuard.wouldLoseTokens || quitGuard?.needsSettling == true else { return .terminateNow }
        terminationPending = true
        Task {
            await sessionGuard.prepareToQuit()
            // Nothing may be awaited between settling drafts and replying: typed text would be lost.
            let allowed = await quitGuard?.mayQuit() ?? true
            if !allowed { sessionGuard.cancelQuit() }
            terminationPending = false
            replyToTermination(sender, allowed)
        }
        return .terminateLater
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        // `-YMAppearance dark|light` pins this app's appearance for checking a
        // theme without switching the whole system.
        switch UserDefaults.standard.string(forKey: "YMAppearance") {
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        default: break
        }
        #endif
        // Before the first window draws, so a pinned appearance never flashes
        // the system one.
        DisplaySettingsStore.applyAppearance(
            AppearanceMode(stored: UserDefaults.standard.string(forKey: DisplaySettingsStore.appearanceKey))
        )
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleQuitEvent(_:withReply:)),
            forEventClass: AEEventClass(kCoreEventClass),
            andEventID: AEEventID(kAEQuitApplication)
        )

        // The first-time install DMG often stays mounted in Finder; eject it.
        InstallerDiskImageCleaner.ejectLeftoverInstallerVolumes()
    }

    @objc private func handleQuitEvent(
        _ event: NSAppleEventDescriptor,
        withReply reply: NSAppleEventDescriptor
    ) {
        requestQuit()
    }

    func requestQuit() {
        // A second terminate while the first waits for its answer ends the app at
        // once, and the unsaved text with it.
        guard !terminationPending else { return }
        allowTerminationWithSheets(NSApp.windows)
        terminate()
    }
}
