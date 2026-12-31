import AppKit
import SwiftUI
import YoruMimizukuKit

struct ReadingRowMarker: NSViewRepresentable {
    let id: String
    let scroller: ReadingScroller

    final class Marker: NSView {
        var rowID = ""
        weak var scroller: ReadingScroller?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { scroller?.register(self) }
        }
    }

    func makeNSView(context: Context) -> Marker {
        let view = Marker()
        view.rowID = id
        view.scroller = scroller
        return view
    }

    func updateNSView(_ view: Marker, context: Context) {
        view.rowID = id
        view.scroller = scroller
        if view.window != nil { scroller.register(view) }
    }
}

// List wraps NSTableView without a public SwiftUI API to read and restore the
// visible row and its top offset in points. Per-row NSView markers also let the
// notification LazyVStack use the same position tracking.
@MainActor
final class ReadingScroller: NSObject {
    private let markers = NSHashTable<ReadingRowMarker.Marker>.weakObjects()
    private weak var scrollView: NSScrollView?
    private var reading: ReadingState?
    private var rowIDs: [String] = []
    private var indices: [String: Int] = [:]
    private var scrollTo: ((String) -> Void)?
    private var moving = false
    private var destination: ReadingPosition?
    private var operation = 0
    private var captureQueued = false
    private var liveScrolling = false
    private var lastScroll = Date.distantPast
    private var previousBounds = NSRect.zero
    private var visibleTops: [(id: String, top: CGFloat)] = []
    // Ignore scroll callbacks caused by our own corrections rather than user input.
    private var adjusting = false
    private var navigating = false
    // Navigation can reach the head while wheel momentum is still producing events.
    private var reachedDestination = false

    private var scrolling: Bool { liveScrolling || Date().timeIntervalSince(lastScroll) <= 0.25 }

    func start(reading: ReadingState, rowIDs: [String], scrollTo: @escaping (String) -> Void) {
        self.reading = reading
        self.scrollTo = scrollTo
        setOrder(rowIDs)
        if let marker = markers.allObjects.first(where: { $0.window != nil }) { register(marker) }
        if let position = reading.position { move(to: position) } else { capture() }
    }

    func stop() {
        operation += 1
        moving = false
        navigating = false
        liveScrolling = false
        scrollTo = nil
        NotificationCenter.default.removeObserver(self)
        scrollView = nil
    }

    func register(_ marker: ReadingRowMarker.Marker) {
        markers.add(marker)
        if reading?.position == nil, !moving {
            DispatchQueue.main.async { [weak self] in self?.capture() }
        }
        guard let scroll = marker.enclosingScrollView, scroll !== scrollView else { return }
        NotificationCenter.default.removeObserver(self)
        scrollView = scroll
        previousBounds = scroll.contentView.bounds
        scroll.contentView.postsBoundsChangedNotifications = true
        scroll.documentView?.postsFrameChangedNotifications = true
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(boundsChanged), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        center.addObserver(self, selector: #selector(documentChanged), name: NSView.frameDidChangeNotification, object: scroll.documentView)
        center.addObserver(self, selector: #selector(liveStarted), name: NSScrollView.willStartLiveScrollNotification, object: scroll)
        center.addObserver(self, selector: #selector(liveEnded), name: NSScrollView.didEndLiveScrollNotification, object: scroll)
        center.addObserver(self, selector: #selector(liveScrolled), name: NSScrollView.didLiveScrollNotification, object: scroll)
    }

    private func setOrder(_ ids: [String]) {
        rowIDs = ids
        indices = Dictionary(ids.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
    }

    func changed(_ ids: [String]) {
        guard ids != rowIDs else { return }
        let appended = ids.starts(with: rowIDs)
        setOrder(ids)
        guard !appended else { return }
        if moving && navigating { realign(); return }
        guard let scroll = scrollView, scroll.documentView is NSTableView else { realign(); return }
        if let retained = visibleTops.first(where: { indices[$0.id] != nil }),
           let index = indices[retained.id], let frame = frame(at: index, in: scroll) {
            // Add only the row's displacement, preserving any scrolling the user
            // has done since capture instead of restoring the captured position.
            shift(by: frame.minY - retained.top, in: scroll)
            cancelAlignment()
            capture()
            if !scrolling { realign() }
        } else if let position = reading?.position {
            cancelAlignment()
            destination = position
            moving = true
            align(number: operation, attempt: 0, stable: 0, once: scrolling)
        }
    }

    func navigate(to position: ReadingPosition?, rowIDs: [String]) {
        setOrder(rowIDs)
        move(to: position)
    }

    private func rect(_ marker: ReadingRowMarker.Marker, in scroll: NSScrollView) -> NSRect? {
        guard marker.window != nil, !marker.isHiddenOrHasHiddenAncestor,
              marker.enclosingScrollView === scroll, let document = scroll.documentView else { return nil }
        return marker.convert(marker.bounds, to: document)
    }

    private func frame(at index: Int, in scroll: NSScrollView) -> NSRect? {
        if let table = scroll.documentView as? NSTableView {
            let extra = table.numberOfRows - rowIDs.count
            // One extra row is the footer; other differences mean the table is
            // still replacing its rows and its indices cannot be trusted yet.
            guard extra == 0 || extra == 1, index < table.numberOfRows else { return nil }
            return table.rect(ofRow: index)
        }
        guard let marker = markers.allObjects.first(where: { $0.rowID == rowIDs[index] && rect($0, in: scroll) != nil }) else { return nil }
        return rect(marker, in: scroll)
    }

    private func shift(by delta: CGFloat, in scroll: NSScrollView) {
        adjusting = true
        defer { adjusting = false }
        let clip = scroll.contentView
        var proposed = clip.bounds
        proposed.origin.y += delta
        clip.scroll(to: clip.constrainBoundsRect(proposed).origin)
        scroll.reflectScrolledClipView(clip)
        previousBounds = clip.bounds
    }

    private func cancelAlignment() {
        operation += 1
        moving = false
        navigating = false
    }

    func capture() {
        guard !moving, let reading, let scroll = scrollView, scroll.window != nil else { return }
        let top = scroll.contentView.bounds.minY + scroll.contentInsets.top
        let candidates: [Int]
        if let table = scroll.documentView as? NSTableView {
            let extra = table.numberOfRows - rowIDs.count
            guard extra == 0 || extra == 1 else { return }
            let range = table.rows(in: scroll.contentView.bounds)
            candidates = range.location == NSNotFound ? [] : Array(range.location..<min(NSMaxRange(range), rowIDs.count))
        } else {
            candidates = markers.allObjects.compactMap { indices[$0.rowID] }
        }
        let visible = candidates.compactMap { index -> (Int, NSRect)? in
            guard let frame = frame(at: index, in: scroll),
                  frame.maxY > top + 0.5, frame.minY < scroll.contentView.bounds.maxY else { return nil }
            return (index, frame)
        }.sorted { $0.1.minY < $1.1.minY }
        visibleTops = visible.map { (rowIDs[$0.0], $0.1.minY) }
        if let (index, frame) = visible.first {
            reading.position = ReadingPosition(rowIDs: rowIDs, index: index, offset: frame.minY - top)
        }
    }

    @objc private func boundsChanged() {
        guard let scroll = scrollView else { return }
        let bounds = scroll.contentView.bounds
        let old = previousBounds
        previousBounds = bounds
        guard !adjusting else { return }
        if old.size != bounds.size { realign(); return }
        guard old.origin != bounds.origin else { return }
        lastScroll = Date()
        guard !captureQueued else { return }
        captureQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.captureQueued = false
            self.capture()
        }
    }

    @objc private func liveStarted() {
        cancelAlignment()
        liveScrolling = true
        lastScroll = Date()
    }

    @objc private func liveScrolled() {
        // Momentum and older mouse wheels may scroll without paired willStart/didEnd events.
        guard !adjusting else { return }
        lastScroll = Date()
        if !navigating || reachedDestination { cancelAlignment() }
        capture()
    }

    @objc private func liveEnded() {
        liveScrolling = false
        lastScroll = Date()
        capture()
    }

    @objc private func documentChanged() {
        // Let scroll-driven height measurements settle for 0.25 seconds before correcting layout drift.
        guard !adjusting, !scrolling,
              let position = reading?.position, let index = position.resolve(in: rowIDs),
              let scroll = scrollView, let frame = frame(at: index, in: scroll) else { return }
        let offset = frame.minY - scroll.contentView.bounds.minY - scroll.contentInsets.top
        if abs(offset - position.offset) >= 0.75 { realign() }
    }

    private func realign() {
        guard scrollTo != nil, let position = moving ? destination : reading?.position else { return }
        destination = position
        moving = true
        operation += 1
        let number = operation
        DispatchQueue.main.async { [weak self] in
            self?.align(number: number, attempt: 0, stable: 0)
        }
    }

    func move(to position: ReadingPosition?) {
        operation += 1
        let number = operation
        destination = position
        moving = true
        navigating = true
        reachedDestination = false
        align(number: number, attempt: 0, stable: 0)
    }

    private func align(number: Int, attempt: Int, stable: Int, once: Bool = false) {
        guard number == operation else { return }
        var nextStable = 0
        if let scroll = scrollView, scroll.window != nil, !rowIDs.isEmpty {
            scroll.layoutSubtreeIfNeeded()
            scroll.documentView?.layoutSubtreeIfNeeded()
            guard number == operation else { return }
            let index = destination?.resolve(in: rowIDs) ?? 0
            let id = rowIDs[index]
            if let frame = frame(at: index, in: scroll) {
                let offset = destination?.resolve(in: rowIDs) == nil ? 0 : destination?.offset ?? 0
                // Keep at least one point of the row visible if its height has shrunk.
                let wanted = max(offset, 1 - frame.height)
                let clip = scroll.contentView
                let delta = frame.minY - clip.bounds.minY - scroll.contentInsets.top - wanted
                let old = clip.bounds.origin
                shift(by: delta, in: scroll)
                if abs(delta) < 0.5 || abs(clip.bounds.minY - old.y) < 0.5 { nextStable = stable + 1 }
                reachedDestination = true
            } else if !(scroll.documentView is NSTableView) {
                // Offscreen rows have no marker; scrollTo materializes the row before precise alignment.
                adjusting = true
                scrollTo?(id)
                adjusting = false
            }
        }
        // Row insertion and height refinement can arrive on later run loops.
        if once || nextStable >= 3 || attempt >= 39 {
            moving = false
            navigating = false
            capture()
            return
        }
        let settled = nextStable
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) { [weak self] in
            self?.align(number: number, attempt: attempt + 1, stable: settled)
        }
    }
}

private struct ReadingPositionModifier: ViewModifier {
    let scroller: ReadingScroller
    let reading: ReadingState
    let rowIDs: [String]
    let currentRowIDs: () -> [String]
    let proxy: ScrollViewProxy

    func body(content: Content) -> some View {
        content
            .onAppear { scroller.start(reading: reading, rowIDs: rowIDs) { proxy.scrollTo($0, anchor: .top) } }
            .onDisappear { scroller.stop() }
            .onChange(of: rowIDs) { _, ids in scroller.changed(ids) }
            .onReceive(reading.moves) { position in
                // The publisher fires before SwiftUI has rebuilt the body with the new rows.
                scroller.navigate(to: position, rowIDs: currentRowIDs())
            }
    }
}

extension View {
    func readingRow(_ id: String, in scroller: ReadingScroller) -> some View {
        background { ReadingRowMarker(id: id, scroller: scroller) }
    }

    func keepsReadingPosition(_ scroller: ReadingScroller, reading: ReadingState, rowIDs: [String],
                              currentRowIDs: @escaping () -> [String], proxy: ScrollViewProxy) -> some View {
        modifier(ReadingPositionModifier(scroller: scroller, reading: reading, rowIDs: rowIDs,
                                         currentRowIDs: currentRowIDs, proxy: proxy))
    }
}
