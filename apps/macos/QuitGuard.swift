import AppKit
import YoruMimizukuKit

@MainActor
final class QuitGuard {
    private let drafts: DraftCenter
    private let ask: @MainActor ([ComposerDraft]) async -> Bool
    private var isChecking = false

    init(drafts: DraftCenter, ask: @escaping @MainActor ([ComposerDraft]) async -> Bool = QuitGuard.confirm) {
        self.drafts = drafts
        self.ask = ask
    }

    var needsSettling: Bool { isChecking || drafts.needsSettling }

    func mayQuit() async -> Bool {
        guard !isChecking else { return false }
        isChecking = true
        defer { isChecking = false }
        let remaining = await drafts.settle()
        guard !remaining.isEmpty else { return true }
        return await ask(remaining)
    }

    private static func confirm(_ remaining: [ComposerDraft]) async -> Bool {
        quits(alert(for: remaining).runModal())
    }

    static func alert(for remaining: [ComposerDraft]) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "下書きを保存できませんでした"
        alert.informativeText = remaining.allSatisfy(\.hasSavedVersion)
            ? "終了すると、最後に保存した後の変更は残りません。"
            : "終了すると、書きかけの投稿は残りません。"
        alert.addButton(withTitle: "編集を続ける").keyEquivalent = "\r"
        alert.addButton(withTitle: "保存せずに終了").hasDestructiveAction = true
        return alert
    }

    static func quits(_ response: NSApplication.ModalResponse) -> Bool {
        response == .alertSecondButtonReturn
    }
}

/// `windows` must include the sheets, as `NSApp.windows` does.
@MainActor
func allowTerminationWithSheets(_ windows: [NSWindow]) {
    for window in windows { window.preventsApplicationTerminationWhenModal = false }
}
