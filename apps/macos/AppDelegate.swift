import AppKit
import Foundation
import YoruMimizukuKit

/// Takes over the quit Apple event that the Dock, log-out and Sparkle's
/// "Install and Restart" send.
///
/// AppKit cancels that event, and ignores `terminate`, while any window has a
/// sheet. Ending the sheets first does not help: SwiftUI attaches them again
/// before the next run-loop turn. So the windows are told not to block
/// termination, and `applicationShouldTerminate` waits for unsaved drafts.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var quitGuard: QuitGuard?
    private var terminationPending = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !terminationPending else { return .terminateLater }
        guard let quitGuard, quitGuard.needsSettling else { return .terminateNow }
        terminationPending = true
        Task {
            let allowed = await quitGuard.mayQuit()
            terminationPending = false
            sender.reply(toApplicationShouldTerminate: allowed)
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
        allowTerminationWithSheets(NSApp.windows)
        NSApp.terminate(nil)
    }
}
