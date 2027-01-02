import AppKit
import SwiftUI
import XCTest
import YoruMimizukuKit

actor DraftFixtureStore: DraftStoring {
    var listing: DraftListing
    var records: [UUID: SavedDraft]
    var fails = false
    var saves = 0
    private var saveWaiter: CheckedContinuation<Void, Never>?
    private var holdsSave = false
    func holdSave() { holdsSave = true }
    var isSaving: Bool { saveWaiter != nil }
    func releaseSave() { holdsSave = false; saveWaiter?.resume(); saveWaiter = nil }

    init(records: [SavedDraft] = [], listing: DraftListing = DraftListing()) {
        self.records = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        self.listing = listing
    }
    func setFails(_ fails: Bool) { self.fails = fails }
    func saveCount() -> Int { saves }
    func list(account: String) -> DraftListing { listing }
    func read(_ id: UUID, account: String) throws -> OpenedDraft {
        guard let record = records[id] else { throw CocoaError(.fileReadNoSuchFile) }
        return OpenedDraft(draft: record)
    }
    func save(_ draft: SavedDraft) async throws {
        if holdsSave { await withCheckedContinuation { saveWaiter = $0 } }
        if fails { throw CocoaError(.fileWriteUnknown) }
        records[draft.id] = draft
        saves += 1
    }
    func delete(_ id: UUID, account: String) throws {
        if fails { throw CocoaError(.fileWriteUnknown) }
        records[id] = nil
    }
}

struct DraftFixtureSubmitter: PostSubmitting {
    func submit(_ draft: PostDraft) async throws -> PostResult {
        XCTFail("Draft UI tests must not submit posts")
        throw CocoaError(.featureUnsupported)
    }
}

@MainActor
private final class OutsideWindow: NSWindow {
    override func setFrameOrigin(_ point: NSPoint) {
        // AppKit moves offscreen windows onto a display when a sheet begins; keep the window and its real sheet outside instead.
        super.setFrameOrigin(NSPoint(x: -30_000, y: -30_000))
    }
}

@MainActor
enum DraftFixtures {
    static let now = Date(timeIntervalSince1970: 1_798_800_000)
    static let account = "did:plc:draft-fixture"

    static func center(_ store: DraftFixtureStore) -> DraftCenter {
        let date = now
        return DraftCenter(store: store, now: { date }, autosaveDelay: .seconds(3600),
                    makeSubmitter: { _ in DraftFixtureSubmitter() })
    }

    static func theme() -> ThemeStore {
        let defaults = UserDefaults(suiteName: "as.ason.YoruMimizuku.draft-tests")!
        let theme = ThemeStore(defaults: defaults)
        theme.reset()
        return theme
    }

    static func window<V: View>(_ view: V, width: CGFloat, appearance: NSAppearance.Name = .aqua, outsideDisplays: Bool = false) -> (NSWindow, NSHostingView<AnyView>) {
        let host = NSHostingView(rootView: AnyView(view.environmentObject(theme())
            .fixedSize(horizontal: false, vertical: true).frame(width: width)))
        host.frame = NSRect(x: 0, y: 0, width: width, height: host.fittingSize.height)
        let window = outsideDisplays
            ? OutsideWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            : NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        if outsideDisplays {
            window.setFrameOrigin(NSPoint(x: -30_000, y: -30_000))
            window.alphaValue = 0
        }
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        CATransaction.flush()
        return (window, host)
    }

    static func descendants<T: NSView>(_ view: NSView, of type: T.Type) -> [T] {
        (view as? T).map { [$0] } ?? view.subviews.flatMap { descendants($0, of: type) }
    }
}
