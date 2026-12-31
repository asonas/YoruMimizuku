import AppKit
import SwiftUI
import XCTest
import YoruMimizukuKit

final class ReadingPositionTests: XCTestCase {
    private actor Pages: TimelineLoading {
        var page: [PostDisplay]
        init(_ page: [PostDisplay]) { self.page = page }
        func set(_ page: [PostDisplay]) { self.page = page }
        func loadPage(cursor: String?) async throws -> TimelinePage {
            TimelinePage(posts: cursor == nil ? page : [], cursor: nil)
        }
    }

    private actor Notices: NotificationsLoading {
        var page: [NotificationGroup]
        init(_ page: [NotificationGroup]) { self.page = page }
        func set(_ page: [NotificationGroup]) { self.page = page }
        func loadLatest() async throws -> [NotificationGroup] { page }
    }

    private actor CursorPages: TimelineLoading {
        var posts: [PostDisplay]
        init(_ posts: [PostDisplay]) { self.posts = posts }
        func set(_ posts: [PostDisplay]) { self.posts = posts }
        func loadPage(cursor: String?) async throws -> TimelinePage {
            let start = cursor.flatMap(Int.init) ?? 0
            let page = Array(posts.dropFirst(start).prefix(50))
            let next = start + page.count
            return TimelinePage(posts: page, cursor: next < posts.count ? String(next) : nil)
        }
    }

    private struct Position {
        let id: String
        let offset: CGFloat
    }

    private actor DelayedPages: TimelineLoading {
        var posts: [PostDisplay]
        var armed = false
        var waiting: [CheckedContinuation<Void, Never>] = []
        init(_ posts: [PostDisplay]) { self.posts = posts }
        func set(_ posts: [PostDisplay]) { self.posts = posts }
        func arm() {
            armed = true
            for continuation in waiting { continuation.resume() }
            waiting.removeAll()
        }
        func loadPage(cursor: String?) async throws -> TimelinePage {
            if cursor != nil {
                if !armed { await withCheckedContinuation { waiting.append($0) } }
                try await Task.sleep(for: .milliseconds(80))
            }
            let start = cursor.flatMap(Int.init) ?? 0
            let page = Array(posts.dropFirst(start).prefix(50))
            return TimelinePage(posts: page, cursor: start + page.count < posts.count ? String(start + page.count) : nil)
        }
    }

    private func regroupingPosts() -> [PostDisplay] {
        (1...150).reversed().map { index in
            let parentIndex = (101...150).contains(index) && index % 3 == 0 ? index - 50 : nil
            let author = parentIndex ?? index
            let parent = parentIndex.map {
                PostDisplay(id: "at://did:plc:author\(author)/app.bsky.feed.post/\($0)",
                            authorDisplayName: "空", authorHandle: "example.test", body: "親の本文",
                            createdAt: CatalogFixtures.now.addingTimeInterval(Double($0)))
            }
            return PostDisplay(id: "at://did:plc:author\(author)/app.bsky.feed.post/\(index)",
                               authorDisplayName: "空", authorHandle: "example.test",
                               body: String(repeating: "本文", count: 20 + index % 7 * 8),
                               createdAt: CatalogFixtures.now.addingTimeInterval(Double(index)),
                               replyParent: parent.map(ReplyParent.init))
        }
    }

    @MainActor private func visibleOffsets(_ table: NSTableView, model: TimelineViewModel,
                                           order: FeedThreading.Order) -> [String: CGFloat] {
        let ids = FeedThreading.items(model.posts, order: order).map(\.id)
        let visible = table.visibleRect
        return Dictionary(uniqueKeysWithValues: ids.indices.compactMap { index in
            let rect = table.rect(ofRow: index)
            return rect.intersects(visible) ? (ids[index], rect.minY - visible.minY) : nil
        })
    }

    @MainActor private func wheelDuringChange(order: FeedThreading.Order) async throws {
        let pages = DelayedPages(order == .fetched ? posts(101...150) : regroupingPosts())
        let model = TimelineViewModel(loader: pages)
        await model.load()
        let (window, host) = makeWindow(feed(model, order: order))
        defer { window.close() }
        await wait(host, for: "50 initial rows") { self.descendants(host, of: NSTableView.self).first?.numberOfRows == 50 }
        let table = try XCTUnwrap(descendants(host, of: NSTableView.self).first)
        if order == .fetched {
            await pages.set(posts(101...250))
            await model.refresh()
            await model.acceptNewPosts()
            // Accepting clears the position until the move to the head ends; scrolling earlier would be undone.
            await wait(host, for: "100 rows and the end of the move to the head") {
                table.numberOfRows == 100 && model.reading.position != nil
            }
        }
        _ = try await scroll(host, table: table, model: model, order: order, row: 44)
        let scrollView = try XCTUnwrap(table.enclosingScrollView)
        let beforeIDs = FeedThreading.items(model.posts, order: order).map(\.id)
        await pages.arm()
        let fetch = Task {
            if order == .fetched {
                await model.fillGap(after: self.posts(201...201)[0].id)
            } else { await model.loadMore() }
        }
        for frame in 0..<24 {
            let before = visibleOffsets(table, model: model, order: order)
            let cg = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                           wheel1: -40, wheel2: 0, wheel3: 0))
            cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: 0)
            scrollView.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: cg)))
            try await Task.sleep(for: .milliseconds(16))
            host.layoutSubtreeIfNeeded()
            let after = visibleOffsets(table, model: model, order: order)
            let movement = before.compactMap { id, offset in after[id].map { offset - $0 } }.sorted()
            XCTAssertFalse(movement.isEmpty, "frame \(frame): no shared visible row")
            if !movement.isEmpty {
                let middle = movement.count / 2
                let median = movement.count % 2 == 0 ? (movement[middle - 1] + movement[middle]) / 2 : movement[middle]
                XCTAssertGreaterThanOrEqual(median, 20, "frame \(frame): wheel motion was cancelled")
            }
            XCTAssertLessThan(table.visibleRect.maxY, table.bounds.maxY - 1, "frame \(frame): reached the tail")
        }
        await fetch.value
        let afterIDs = FeedThreading.items(model.posts, order: order).map(\.id)
        XCTAssertEqual(afterIDs.count, beforeIDs.count + 50)
        XCTAssertEqual(table.numberOfRows - afterIDs.count, model.isLoadingMore ? 1 : 0)
        if order == .threaded {
            XCTAssertNotEqual(Array(afterIDs.prefix(beforeIDs.count)), beforeIDs)
        }
    }

    @MainActor func testWheelContinuesDuringGapInsertion() async throws {
        try await wheelDuringChange(order: .fetched)
    }

    @MainActor func testWheelContinuesDuringThreadRegrouping() async throws {
        try await wheelDuringChange(order: .threaded)
    }

    @MainActor func testThreadedGapInsertionPreservesStationaryPosition() async throws {
        let pages = DelayedPages(posts(101...150, threaded: true))
        let model = TimelineViewModel(loader: pages)
        await model.load()
        let (window, host) = makeWindow(feed(model, order: .threaded))
        defer { window.close() }
        await wait(host, for: "50 initial rows") { self.descendants(host, of: NSTableView.self).first?.numberOfRows == 50 }
        let table = try XCTUnwrap(descendants(host, of: NSTableView.self).first)
        let before = try await scroll(host, table: table, model: model, order: .threaded, row: 1)
        await pages.set(posts(101...250, threaded: true))
        await model.refresh()
        await model.acceptNewPosts()
        await wait(host, for: "new head") {
            self.matches(self.top(table, model: model, order: .threaded),
                         Position(id: FeedThreading.items(model.posts, order: .threaded)[0].id, offset: 0))
        }
        model.reading.returnToPosition()
        await wait(host, for: "return before insertion") { self.matches(self.top(table, model: model, order: .threaded), before) }
        await unchanged(host)
        await pages.arm()
        await model.fillGap(after: posts(201...201, threaded: true)[0].id)
        await wait(host, for: "150 rows and stationary position") {
            table.numberOfRows == 150 && self.matches(self.top(table, model: model, order: .threaded), before)
        }
    }

    private func posts(_ range: ClosedRange<Int>, threaded: Bool = false) -> [PostDisplay] {
        var rows: [PostDisplay] = []
        for index in range {
            let author = threaded ? index / 2 * 2 : index
            let parent = threaded && index % 2 == 1 ? rows.last : nil
            rows.append(PostDisplay(id: "at://did:plc:author\(author)/app.bsky.feed.post/\(index)",
                        authorDisplayName: "空", authorHandle: "example.test",
                        body: String(repeating: "本文", count: 5 + (index % 7) * 12),
                        createdAt: CatalogFixtures.now.addingTimeInterval(Double(index)),
                        replyParent: parent.map(ReplyParent.init)))
        }
        return rows.reversed()
    }

    @MainActor private func descendants<T: NSView>(_ view: NSView, of type: T.Type) -> [T] {
        (view as? T).map { [$0] } ?? view.subviews.flatMap { descendants($0, of: type) }
    }

    @MainActor private func wait(_ host: NSView, for expectation: String,
                                 until condition: () -> Bool,
                                 file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = Date().addingTimeInterval(10)
        var consecutive = 0
        repeat {
            host.layoutSubtreeIfNeeded()
            consecutive = condition() ? consecutive + 1 : 0
            if consecutive >= 4 { return }
            try? await Task.sleep(for: .milliseconds(10))
        } while Date() < deadline
        let last = noticeTop(host).map { "id=\($0.id), offset=\($0.offset) pt" } ?? "no visible row marker"
        let rows = descendants(host, of: NSTableView.self).map { String($0.numberOfRows) }.joined(separator: ", ")
        XCTFail("Timed out waiting for \(expectation); last top: \(last); table row counts: [\(rows)]", file: file, line: line)
    }

    @MainActor private func unchanged(_ host: NSView) async {
        try? await Task.sleep(for: .milliseconds(200))
        host.layoutSubtreeIfNeeded()
    }

    @MainActor private func makeWindow(_ view: AnyView) -> (NSWindow, NSHostingView<AnyView>) {
        let defaults = UserDefaults(suiteName: "as.ason.YoruMimizuku.reading-position-tests")!
        let host = NSHostingView(rootView: AnyView(view
            .environmentObject(ThemeStore(defaults: defaults))
            .environmentObject(DisplaySettingsStore(defaults: defaults))
            .environmentObject(ToastCenter())))
        host.sizingOptions = []
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 700),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        return (window, host)
    }

    @MainActor private func feed(_ model: TimelineViewModel, order: FeedThreading.Order) -> AnyView {
        let defaults = UserDefaults(suiteName: "as.ason.YoruMimizuku.reading-position-tests")!
        return AnyView(FeedView(model: model, now: CatalogFixtures.now, order: order,
                                onImageTap: { _, _ in }, onOpenConversation: { _ in }, title: "フォロー中")
            .environmentObject(ThemeStore(defaults: defaults))
            .environmentObject(DisplaySettingsStore(defaults: defaults))
            .environmentObject(ToastCenter()))
    }

    @MainActor private func top(_ table: NSTableView, model: TimelineViewModel,
                                order: FeedThreading.Order) -> Position? {
        let y = table.visibleRect.minY + (table.enclosingScrollView?.contentInsets.top ?? 0)
        let row = table.rows(in: NSRect(x: 0, y: y + 0.5, width: table.bounds.width, height: 1)).location
        let ids = FeedThreading.items(model.posts, order: order).map(\.id)
        guard ids.indices.contains(row) else { return nil }
        return Position(id: ids[row], offset: table.rect(ofRow: row).minY - y)
    }

    @MainActor private func matches(_ actual: Position?, _ expected: Position, offset: Bool = true) -> Bool {
        actual?.id == expected.id && (!offset || abs((actual?.offset ?? .infinity) - expected.offset) < 0.75)
    }

    @MainActor private func scroll(_ host: NSView, table: NSTableView, model: TimelineViewModel,
                                   order: FeedThreading.Order, row: Int) async throws -> Position {
        // Measure preceding rows rather than relying on estimated table heights.
        for index in 0...row {
            table.scroll(NSPoint(x: 0, y: table.rect(ofRow: index).minY))
            host.layoutSubtreeIfNeeded()
            await Task.yield()
        }
        table.scroll(NSPoint(x: 0, y: table.rect(ofRow: row).minY + 30))
        let id = FeedThreading.items(model.posts, order: order)[row].id
        await wait(host, for: "\(id) at offset -30 pt") { self.matches(self.top(table, model: model, order: order), Position(id: id, offset: -30)) }
        return try XCTUnwrap(top(table, model: model, order: order))
    }

    @MainActor private func check(newPosts: Int, order: FeedThreading.Order = .fetched) async throws {
        let pages = Pages(posts(101...150, threaded: order == .threaded))
        let model = TimelineViewModel(loader: pages)
        await model.load()
        let (window, host) = makeWindow(feed(model, order: order))
        defer { window.close() }
        await wait(host, for: "50 initial rows") { self.descendants(host, of: NSTableView.self).first?.numberOfRows == 50 }
        let table = try XCTUnwrap(descendants(host, of: NSTableView.self).first)
        let before = try await scroll(host, table: table, model: model, order: order, row: 25)
        await pages.set(posts((101 + newPosts)...(150 + newPosts), threaded: order == .threaded))
        await model.refresh()
        await unchanged(host)
        XCTAssertTrue(matches(top(table, model: model, order: order), before))
        XCTAssertEqual(model.reading.newCount, min(newPosts, 50))
        if newPosts == 10 || newPosts == 60 {
            await model.acceptNewPosts()
            let head = try XCTUnwrap(model.posts.first?.id)
            XCTAssertEqual(head, posts((150 + newPosts)...(150 + newPosts)).first?.id)
            await wait(host, for: "\(head) at offset 0 pt") { self.matches(self.top(table, model: model, order: order), Position(id: head, offset: 0)) }
            model.reading.returnToPosition()
            await wait(host, for: "\(before.id) at offset \(before.offset) pt") { self.matches(self.top(table, model: model, order: order), before) }
        }
    }

    @MainActor func testArrivalsPreservePosition() async throws {
        for count in [0, 1, 3, 10, 20, 60] { try await check(newPosts: count) }
    }

    @MainActor func testThreadedArrivalsPreservePosition() async throws {
        for count in [0, 1, 3, 10, 20, 60] { try await check(newPosts: count, order: .threaded) }
    }

    @MainActor private func switching(order: FeedThreading.Order) async throws {
        let first = TimelineViewModel(loader: Pages(posts(101...150, threaded: order == .threaded)))
        let second = TimelineViewModel(loader: Pages(posts(201...250, threaded: order == .threaded)))
        await first.load()
        await second.load()
        let (window, host) = makeWindow(feed(first, order: order))
        defer { window.close() }
        await wait(host, for: "50 initial rows") { self.descendants(host, of: NSTableView.self).first?.numberOfRows == 50 }
        let table = try XCTUnwrap(descendants(host, of: NSTableView.self).first)
        let a = try await scroll(host, table: table, model: first, order: order, row: 25)
        host.rootView = AnyView(EmptyView())
        await wait(host, for: "table removal") { self.descendants(host, of: NSTableView.self).isEmpty }
        host.rootView = feed(second, order: order)
        await wait(host, for: "50 rows in the other tab") { self.descendants(host, of: NSTableView.self).first?.numberOfRows == 50 }
        let other = try XCTUnwrap(descendants(host, of: NSTableView.self).first)
        let b = try await scroll(host, table: other, model: second, order: order, row: 18)
        for (model, position) in [(first, a), (second, b)] {
            host.rootView = AnyView(EmptyView())
            await wait(host, for: "table removal") { self.descendants(host, of: NSTableView.self).isEmpty }
            host.rootView = feed(model, order: order)
            await wait(host, for: "\(position.id) at offset \(position.offset) pt in restored tab") {
                guard let table = self.descendants(host, of: NSTableView.self).first else { return false }
                return self.matches(self.top(table, model: model, order: order), position)
            }
        }
    }

    @MainActor func testTabsRestorePositions() async throws { try await switching(order: .fetched) }
    @MainActor func testThreadedTabsRestorePositions() async throws { try await switching(order: .threaded) }

    @MainActor func testMuteAndResizePreserveReadingRow() async throws {
        let model = TimelineViewModel(loader: Pages(posts(101...150)))
        await model.load()
        let (window, host) = makeWindow(feed(model, order: .fetched))
        defer { window.close() }
        await wait(host, for: "50 initial rows") { self.descendants(host, of: NSTableView.self).first?.numberOfRows == 50 }
        let table = try XCTUnwrap(descendants(host, of: NSTableView.self).first)
        let before = try await scroll(host, table: table, model: model, order: .fetched, row: 25)
        model.removePosts(byAuthor: "did:plc:author145")
        XCTAssertEqual(model.posts.count, 49)
        await wait(host, for: "\(before.id) at offset \(before.offset) pt after mute") { self.matches(self.top(table, model: model, order: .fetched), before) }
        window.setContentSize(NSSize(width: 420, height: 700))
        await wait(host, for: "\(before.id) after resize") { self.matches(self.top(table, model: model, order: .fetched), before, offset: false) }
    }

    @MainActor func testFillingGapPreservesPosition() async throws {
        let pages = CursorPages(posts(101...150))
        let model = TimelineViewModel(loader: pages)
        await model.load()
        let (window, host) = makeWindow(feed(model, order: .fetched))
        defer { window.close() }
        await wait(host, for: "50 initial rows") { self.descendants(host, of: NSTableView.self).first?.numberOfRows == 50 }
        let table = try XCTUnwrap(descendants(host, of: NSTableView.self).first)
        let before = try await scroll(host, table: table, model: model, order: .fetched, row: 1)
        await pages.set(posts(101...210))
        await model.refresh()
        await model.acceptNewPosts()
        let head = try XCTUnwrap(model.posts.first?.id)
        await wait(host, for: "head \(head) at offset 0 pt") {
            self.matches(self.top(table, model: model, order: .fetched), Position(id: head, offset: 0))
        }
        model.reading.returnToPosition()
        await wait(host, for: "return to \(before.id) at offset \(before.offset) pt") {
            self.matches(self.top(table, model: model, order: .fetched), before)
        }
        let gapID = try XCTUnwrap(posts(161...161).first?.id)
        await model.fillGap(after: gapID)
        await wait(host, for: "gap closed and 110 rows") {
            !model.hasGap(after: gapID) && model.posts.count == 110 && table.numberOfRows == 110
        }
        await wait(host, for: "\(before.id) at offset \(before.offset) pt after filling the gap") {
            self.matches(self.top(table, model: model, order: .fetched), before)
        }
    }

    @MainActor func testMuteDuringLiveScrollPreservesPosition() async throws {
        let model = TimelineViewModel(loader: Pages(posts(101...150)))
        await model.load()
        let (window, host) = makeWindow(feed(model, order: .fetched))
        defer { window.close() }
        await wait(host, for: "50 initial rows") { self.descendants(host, of: NSTableView.self).first?.numberOfRows == 50 }
        let table = try XCTUnwrap(descendants(host, of: NSTableView.self).first)
        _ = try await scroll(host, table: table, model: model, order: .fetched, row: 25)
        let scrollView = try XCTUnwrap(table.enclosingScrollView)
        NotificationCenter.default.post(name: NSScrollView.willStartLiveScrollNotification, object: scrollView)
        table.scroll(NSPoint(x: 0, y: table.visibleRect.minY + 8))
        await unchanged(host)
        let before = try XCTUnwrap(top(table, model: model, order: .fetched))
        model.removePosts(byAuthor: "did:plc:author145")
        XCTAssertEqual(model.posts.count, 49)
        await wait(host, for: "\(before.id) at offset \(before.offset) pt during live scroll") {
            self.matches(self.top(table, model: model, order: .fetched), before)
        }
        NotificationCenter.default.post(name: NSScrollView.didEndLiveScrollNotification, object: scrollView)
        await wait(host, for: "\(before.id) at offset \(before.offset) pt after live scroll") {
            self.matches(self.top(table, model: model, order: .fetched), before)
        }
    }

    private func notices(_ range: ClosedRange<Int>) -> [NotificationGroup] {
        range.reversed().map { index in
            NotificationGroup(id: "notice\(index)", reason: .mention,
                              actors: [.init(displayName: "空", handle: "example.test", avatarURL: nil)],
                              subjectURI: nil, text: String(repeating: "通知本文", count: index % 7 + 1),
                              latestCreatedAt: CatalogFixtures.now.addingTimeInterval(Double(index)), isRead: true)
        }
    }

    @MainActor private func noticeTop(_ host: NSView) -> Position? {
        descendants(host, of: ReadingRowMarker.Marker.self).compactMap { marker -> (Position, CGFloat)? in
            guard let scroll = marker.enclosingScrollView, let document = scroll.documentView else { return nil }
            let rect = marker.convert(marker.bounds, to: document)
            let top = scroll.contentView.bounds.minY + scroll.contentInsets.top
            guard rect.maxY > top + 0.5 else { return nil }
            return (Position(id: marker.rowID, offset: rect.minY - top), rect.minY)
        }.min { $0.1 < $1.1 }?.0
    }

    @MainActor func testNotificationsHoldAcceptReturnAndRestore() async throws {
        let pages = Notices(notices(101...150))
        let model = NotificationsViewModel(loader: pages)
        await model.load()
        let defaults = UserDefaults(suiteName: "as.ason.YoruMimizuku.reading-position-tests")!
        func content() -> AnyView {
            AnyView(NotificationsView(model: model, now: CatalogFixtures.now)
                .environmentObject(ThemeStore(defaults: defaults)))
        }
        let (window, host) = makeWindow(content())
        defer { window.close() }
        await wait(host, for: "a visible notification row") { self.noticeTop(host) != nil }
        let scroll = try XCTUnwrap(descendants(host, of: ReadingRowMarker.Marker.self).first?.enclosingScrollView)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 1200))
        scroll.reflectScrolledClipView(scroll.contentView)
        await wait(host, for: "a notification row below notice150") { self.noticeTop(host).map { $0.id != "notice150" } ?? false }
        let before = try XCTUnwrap(noticeTop(host))
        await pages.set(notices(111...160))
        await model.refresh()
        await unchanged(host)
        XCTAssertTrue(matches(noticeTop(host), before))
        XCTAssertEqual(model.reading.newCount, 10)
        await model.acceptNewItems()
        await wait(host, for: "notice160 at offset 0 pt") { self.matches(self.noticeTop(host), Position(id: "notice160", offset: 0)) }
        model.reading.returnToPosition()
        await wait(host, for: "\(before.id) at offset \(before.offset) pt") { self.matches(self.noticeTop(host), before) }
        host.rootView = AnyView(EmptyView())
        await wait(host, for: "notification marker removal") { self.descendants(host, of: ReadingRowMarker.Marker.self).isEmpty }
        host.rootView = content()
        await wait(host, for: "\(before.id) at offset \(before.offset) pt after restoring notifications") { self.matches(self.noticeTop(host), before) }
    }
}
