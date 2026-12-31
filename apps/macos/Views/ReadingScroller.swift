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
    }

    private func setOrder(_ ids: [String]) {
        rowIDs = ids
        indices = Dictionary(ids.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
    }

    func changed(_ ids: [String]) {
        guard ids != rowIDs else { return }
        let appended = ids.starts(with: rowIDs)
        setOrder(ids)
        if !appended { realign() }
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

    func capture() {
        guard !moving, let reading, let scroll = scrollView, scroll.window != nil else { return }
        let top = scroll.contentView.bounds.minY + scroll.contentInsets.top
        let visible = markers.allObjects.compactMap { marker -> (Int, NSRect)? in
            guard let index = indices[marker.rowID], let frame = rect(marker, in: scroll),
                  frame.maxY > top + 0.5 else { return nil }
            return (index, frame)
        }.min { $0.1.minY < $1.1.minY }
        if let (index, frame) = visible {
            reading.position = ReadingPosition(rowIDs: rowIDs, index: index, offset: frame.minY - top)
        }
    }

    @objc private func boundsChanged() {
        guard let scroll = scrollView else { return }
        let bounds = scroll.contentView.bounds
        let old = previousBounds
        previousBounds = bounds
        if old.size != bounds.size { realign(); return }
        guard old.origin != bounds.origin, !moving else { return }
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
        operation += 1
        moving = false
        liveScrolling = true
        lastScroll = Date()
    }

    @objc private func liveEnded() {
        liveScrolling = false
        lastScroll = Date()
        capture()
    }

    @objc private func documentChanged() {
        // Let scroll-driven height measurements settle for 0.25 seconds before correcting layout drift.
        guard !liveScrolling, Date().timeIntervalSince(lastScroll) > 0.25,
              let position = reading?.position, let index = position.resolve(in: rowIDs),
              let scroll = scrollView,
              let marker = markers.allObjects.first(where: { $0.rowID == rowIDs[index] }),
              let frame = rect(marker, in: scroll) else { return }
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
        align(number: number, attempt: 0, stable: 0)
    }

    private func align(number: Int, attempt: Int, stable: Int) {
        guard number == operation else { return }
        var nextStable = 0
        if let scroll = scrollView, scroll.window != nil, !rowIDs.isEmpty {
            scroll.layoutSubtreeIfNeeded()
            scroll.documentView?.layoutSubtreeIfNeeded()
            guard number == operation else { return }
            let index = destination?.resolve(in: rowIDs) ?? 0
            let id = rowIDs[index]
            if let marker = markers.allObjects.first(where: { $0.rowID == id && rect($0, in: scroll) != nil }),
               let frame = rect(marker, in: scroll) {
                let offset = destination?.resolve(in: rowIDs) == nil ? 0 : destination?.offset ?? 0
                // Keep at least one point of the row visible if its height has shrunk.
                let wanted = max(offset, 1 - frame.height)
                let clip = scroll.contentView
                let delta = frame.minY - clip.bounds.minY - scroll.contentInsets.top - wanted
                let old = clip.bounds.origin
                var proposed = clip.bounds
                proposed.origin.y += delta
                clip.scroll(to: clip.constrainBoundsRect(proposed).origin)
                scroll.reflectScrolledClipView(clip)
                if abs(delta) < 0.5 || abs(clip.bounds.minY - old.y) < 0.5 { nextStable = stable + 1 }
            } else {
                // Offscreen rows have no marker; scrollTo materializes the row before precise alignment.
                scrollTo?(id)
            }
        }
        // Row insertion and height refinement can arrive on later run loops.
        if nextStable >= 3 || attempt >= 39 {
            moving = false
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
