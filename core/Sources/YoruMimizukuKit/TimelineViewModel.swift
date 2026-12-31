import Foundation
import BlueskyCore

/// One fetched page of the timeline: the rows plus the cursor that fetches the
/// next (older) page. A nil `cursor` means there is nothing older to load.
public struct TimelinePage: Equatable, Sendable {
    public let posts: [PostDisplay]
    public let cursor: String?

    public init(posts: [PostDisplay], cursor: String?) {
        self.posts = posts
        self.cursor = cursor
    }
}

/// Loads a page of timeline rows as UI-ready `PostDisplay` values. Passing the
/// previous page's `cursor` fetches the next (older) page; passing `nil` fetches
/// the freshest page. The app provides the live implementation (authenticated
/// XRPC + mapping); tests inject a stub. Keeps `TimelineViewModel` free of
/// OS/network concerns.
public protocol TimelineLoading: Sendable {
    func loadPage(cursor: String?) async throws -> TimelinePage
}

/// Drives the timeline screen: holds the load state machine plus the pagination
/// cursor so the view can append older posts (infinite scroll) and merge fresh
/// ones on top (periodic refresh). `@MainActor` because it is bound to SwiftUI;
/// the network work happens inside the injected loader.
@MainActor
public final class TimelineViewModel: ObservableObject {
    public enum State: Equatable {
        case idle
        case loading
        case loaded([PostDisplay])
        case failed(LoadFailure)

        /// True while the initial load is in flight, used to disable controls.
        public var isLoading: Bool {
            if case .loading = self { return true }
            return false
        }
    }

    @Published public private(set) var state: State = .idle
    /// True while an older page is being appended, used to show a footer spinner
    /// and to coalesce repeated infinite-scroll triggers into one request.
    @Published public private(set) var isLoadingMore = false
    /// Count of posts newer than the last item the viewer saw on this tab. Drives
    /// the sidebar badge. Always 0 while the tab is active.
    @Published public private(set) var unreadCount = 0
    public let reading = ReadingState()
    private var isHolding = false
    /// The latest merged rows, held separately so arrivals cannot move the reader.
    private var arrived: [PostDisplay]?
    private var known: [PostDisplay] { arrived ?? posts }
    /// Cursors bridging disconnected head pages to the older rows still being read.
    private var gaps: [String: String] = [:]
    private var fillingGaps: Set<String> = []

    /// Cursor for the next older page; nil before the first load and once the
    /// feed has been exhausted.
    private var cursor: String?
    /// The head post id at the moment the tab was last seen; the unread boundary.
    private var lastSeenTopID: String?
    /// True while this tab is the selected one. Active tabs keep their unread at 0.
    private var isActive = false
    /// The running refresh loop, or nil when not polling.
    private var pollingTask: Task<Void, Never>?
    /// Bumped by every `load()`. A response belonging to an older load (one that a
    /// polling restart superseded) is dropped instead of replacing newer state.
    private var loadGeneration = 0
    /// Order of head-page requests (`load` and `refresh`). A head response older
    /// than the newest one already applied is dropped, so an earlier refresh that
    /// finishes last cannot push newer posts down.
    private var headRequestCount = 0
    private var appliedHeadRequest = 0
    /// Bumped whenever the rows are replaced (`load()` or a refresh that starts
    /// over). An older-page fetch from before that belongs to rows no longer
    /// shown: its page is dropped and it no longer holds `isLoadingMore`.
    private var pageGeneration = 0
    private let loader: TimelineLoading
    private let interactor: PostInteracting?
    private let tracer: SignpostTracing

    /// `interactions` is shared with the window's other view models, so a like
    /// or repost shows in all of them; without it this timeline keeps its own.
    public init(
        loader: TimelineLoading,
        interactor: PostInteracting? = nil,
        interactions: SharedPostInteractions? = nil,
        tracer: SignpostTracing = NoopSignpostTracing()
    ) {
        self.loader = loader
        self.interactor = interactor
        self.interactions = interactions ?? SharedPostInteractions()
        self.tracer = tracer
        self.interactions.register(self) { [weak self] id, transform in self?.update(id, transform) ?? false }
    }

    /// Toggle the viewer's like on `post`, updating the row optimistically and
    /// reconciling with the network. No-op when no interactor was injected.
    public func toggleLike(_ post: PostDisplay) async {
        await controller?.toggleLike(post.id)
    }

    /// Toggle the viewer's repost on `post`, updating optimistically. No-op when no
    /// interactor was injected.
    public func toggleRepost(_ post: PostDisplay) async {
        await controller?.toggleRepost(post.id)
    }

    /// Repost (`on`) or undo the repost of `post`. Unlike a toggle, this does
    /// nothing when the post is already in that state by the time it runs.
    public func setRepost(_ post: PostDisplay, on: Bool) async {
        await controller?.setRepost(post.id, on: on)
    }

    /// Whether a repost change for `post` is still being sent.
    public func isSendingRepost(_ post: PostDisplay) -> Bool {
        pending.contains(post.id, .repost)
    }

    /// Delete the viewer's own `post`: remove its row immediately, then call the
    /// network. If the delete fails the row is restored at its original position so
    /// a transient error never silently drops a post the server still holds. No-op
    /// without an injected interactor or when the post is not in the loaded list.
    public func deletePost(_ post: PostDisplay) async {
        guard let interactor else { return }
        guard known.contains(where: { $0.id == post.id }) else { return }
        let original = known
        let shownIndex = posts.firstIndex { $0.id == post.id }
        let shown = posts.first { $0.id == post.id }
        let arrivedIndex = arrived?.firstIndex { $0.id == post.id }
        let held = arrived?.first { $0.id == post.id }
        changeLists { $0.removeAll { $0.id == post.id } }
        relocateGaps(from: original)
        recountNewItems()
        do {
            try await interactor.deletePost(uri: post.id)
        } catch {
            if let shownIndex, let shown, case var .loaded(latest) = state,
               !latest.contains(where: { $0.id == post.id }) {
                latest.insert(shown, at: min(shownIndex, latest.count))
                state = .loaded(latest)
            }
            if let arrivedIndex, let held, var latest = arrived,
               !latest.contains(where: { $0.id == post.id }) {
                latest.insert(held, at: min(arrivedIndex, latest.count))
                arrived = latest
            }
            recountNewItems()
        }
    }

    /// Authors the viewer muted while this timeline was open. Fetches already
    /// under way when they were muted are filtered too.
    private var hiddenAuthors: Set<String> = []

    private let interactions: SharedPostInteractions
    private var pending: PendingInteractions { interactions.pending }

    /// The posts of `fetch` (from `pending.fetchStarted()`) as shown: muted
    /// authors dropped, and the viewer's likes and reposts the server's copy may
    /// not show yet applied on top. Nil `fetch` re-filters posts already shown.
    private func visible(_ posts: [PostDisplay], fetch: Int? = nil) -> [PostDisplay] {
        let shown = hiddenAuthors.isEmpty ? posts : posts.filter { !hiddenAuthors.contains(ATURI.repo($0.id) ?? "") }
        return shown.map { pending.applied(to: $0, fetch: fetch) }
    }

    /// Drop every post by `did`, now and in later fetches, after the viewer muted
    /// that account. If the unread boundary sat on one of their posts it moves
    /// to the next remaining post, so the rest do not all turn unread.
    public func removePosts(byAuthor did: String) {
        hiddenAuthors.insert(did)
        guard case .loaded = state else { return }
        let current = known
        let kept = visible(current)
        // With no later post kept, the removed id stays the boundary: every
        // kept post is above it, which is what is unread.
        if let boundary = lastSeenTopID, !kept.contains(where: { $0.id == boundary }),
           let index = current.firstIndex(where: { $0.id == boundary }),
           let next = current[index...].first(where: { kept.contains($0) }) {
            lastSeenTopID = next.id
        }
        changeLists { $0 = visible($0) }
        relocateGaps(from: current)
        recountNewItems()
        if !isActive {
            unreadCount = UnreadCounter.unread(ids: kept.map(\.id), since: lastSeenTopID)
        }
    }

    /// A controller bound to this view model's post storage, or nil without an
    /// injected interactor.
    private var controller: PostInteractionController? {
        guard let interactor else { return nil }
        return PostInteractionController(
            interactor: interactor,
            interactions: interactions,
            currentPost: { [weak self] id in self?.post(id: id) }
        )
    }

    private func post(id: String) -> PostDisplay? {
        known.first { $0.id == id }
    }

    /// Apply a like or repost change to every row of the post, if shown, and
    /// return whether a row changed.
    private func update(_ id: String, _ transform: (inout PostDisplay) -> Void) -> Bool {
        changeLists { rows in
            for index in rows.indices where rows[index].id == id { transform(&rows[index]) }
        }
    }

    /// Convenience accessor for the currently loaded posts (empty otherwise).
    public var posts: [PostDisplay] {
        if case let .loaded(posts) = state { return posts }
        return []
    }

    /// Whether an older page can still be fetched.
    public var canLoadMore: Bool { cursor != nil }

    /// Load the freshest timeline page, moving through loading -> loaded/failed.
    /// Wrapped in a signposted interval so the end-to-end load time (network +
    /// decode + mapping) is visible in Instruments.
    /// Returns whether the fetch succeeded, so the polling loop can drive its backoff.
    @discardableResult
    public func load() async -> Bool {
        let endInterval = tracer.beginInterval("Timeline load")
        loadGeneration += 1
        let generation = loadGeneration
        headRequestCount += 1
        let request = headRequestCount
        state = .loading
        do {
            let fetch = pending.fetchStarted()
            defer { pending.fetchFinished(fetch) }
            let page = try await loader.loadPage(cursor: nil)
            guard generation == loadGeneration else { endInterval("superseded"); return true }
            appliedHeadRequest = request
            startNewPages()
            cursor = page.cursor
            arrived = nil
            reading.newCount = 0
            state = .loaded(visible(page.posts, fetch: fetch))
            onItemsChanged()
            endInterval("loaded \(page.posts.count) posts")
            // A page made only of muted posts leaves no row to scroll to, so the
            // next page would never be requested; fetch it now.
            if posts.isEmpty, !page.posts.isEmpty, cursor != nil {
                await loadMore()
            }
            return true
        } catch {
            SessionExpiry.reportIfExpired(error)
            guard generation == loadGeneration else { endInterval("superseded"); return false }
            state = .failed(LoadFailure(error))
            endInterval("failed")
            return false
        }
    }

    /// Append the next older page (infinite scroll). No-op unless we are in the
    /// loaded state, have a cursor, and no append is already in flight. Newly
    /// fetched posts already present (by id) are dropped so a shifting feed never
    /// duplicates a row. The page is merged into the rows as they are when it
    /// arrives, so a head refresh that finished meanwhile is kept.
    public func loadMore() async {
        guard case .loaded = state, !isLoadingMore, let cursor else { return }
        let generation = pageGeneration
        isLoadingMore = true
        defer { if generation == pageGeneration { isLoadingMore = false } }
        do {
            let fetch = pending.fetchStarted()
            defer { pending.fetchFinished(fetch) }
            let page = try await loader.loadPage(cursor: cursor)
            guard generation == pageGeneration, case .loaded = state else { return }
            self.cursor = page.cursor
            // Appending older posts to the tail never moves the head, so the unread
            // boundary is unaffected; no onItemsChanged() needed here.
            let additions = visible(page.posts, fetch: fetch)
            changeLists { $0 = Self.merging($0, appending: additions) }
            recountNewItems()
        } catch {
            SessionExpiry.reportIfExpired(error)
            // Keep the existing rows; a later scroll or refresh can retry.
        }
    }

    /// Begin holding arrivals after this screen first appears, preserving the reader's rows.
    /// Unvisited tabs still show the latest page; iPad does not opt in.
    public func holdNewPosts() { isHolding = true }

    /// Apply held arrivals and remember where the reader can return.
    public func acceptNewPosts() async {
        guard case .loaded = state else { await load(); return }
        if reading.newCount == 0 { await refresh() }
        guard reading.newCount > 0, let arrived else { return }
        let byID = Dictionary(arrived.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let moved = Set(posts.compactMap { post in
            byID[post.id].flatMap { $0.contextLabel != post.contextLabel ? post.id : nil }
        })
        let position = reading.position?.excluding(moved)
        state = .loaded(arrived)
        self.arrived = nil
        reading.showHead(returningTo: position)
    }

    private func recountNewItems() {
        let shown = Set(posts.map(\.id))
        reading.newCount = arrived?.filter { !shown.contains($0.id) }.count ?? 0
    }

    @discardableResult
    private func changeLists(_ transform: (inout [PostDisplay]) -> Void) -> Bool {
        // Apply changes to both lists so accepting held items cannot restore stale posts or state.
        var shown = posts
        transform(&shown)
        let changed = shown != posts
        if changed { state = .loaded(shown) }
        var pendingChanged = false
        if var pending = arrived {
            let before = pending
            transform(&pending)
            pendingChanged = pending != before
            arrived = pending
        }
        return changed || pendingChanged
    }

    private func relocateGaps(from original: [PostDisplay]) {
        // If the row above a gap disappears, attach the gap to the preceding surviving row.
        let remaining = Set(known.map(\.id))
        for post in original where !remaining.contains(post.id) {
            guard let cursor = gaps.removeValue(forKey: post.id),
                  let index = original.firstIndex(where: { $0.id == post.id }),
                  let previous = original[..<index].last(where: { remaining.contains($0.id) }) else { continue }
            if gaps[previous.id] == nil { gaps[previous.id] = cursor }
        }
    }

    public func hasGap(after id: String) -> Bool { gaps[id] != nil }

    /// A repost can move an old post into the head without bridging the missing pages.
    private func connects(_ page: [PostDisplay], to rows: [PostDisplay]) -> Bool {
        let existing = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return page.contains { post in
            existing[post.id].map { $0.contextLabel == post.contextLabel } ?? false
        }
    }

    /// Called when the row above a gap becomes visible. Continue through pages containing only hidden posts.
    public func fillGap(after id: String) async {
        guard let initialCursor = gaps[id], !fillingGaps.contains(id) else { return }
        let generation = pageGeneration
        fillingGaps.insert(id)
        defer { if generation == pageGeneration { fillingGaps.remove(id) } }
        var nextCursor = initialCursor
        do {
            while true {
                let fetch = pending.fetchStarted()
                defer { pending.fetchFinished(fetch) }
                let page = try await loader.loadPage(cursor: nextCursor)
                guard generation == pageGeneration, gaps[id] == nextCursor else { return }
                let current = known
                let ids = Set(current.map(\.id))
                let additions = Self.merging(visible(page.posts, fetch: fetch), appending: []).filter { !ids.contains($0.id) }
                changeLists { rows in
                    guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
                    rows.insert(contentsOf: additions, at: index + 1)
                }
                let finished = connects(page.posts, to: current) || page.cursor == nil || page.cursor == nextCursor
                gaps[id] = nil
                recountNewItems()
                if finished { return }
                guard let cursor = page.cursor else { return }
                if let last = additions.last {
                    if gaps[last.id] == nil { gaps[last.id] = cursor }
                    return
                }
                gaps[id] = cursor
                nextCursor = cursor
            }
        } catch {
            SessionExpiry.reportIfExpired(error)
        }
    }

    /// Refresh the head of the feed, merging fresh posts above the current rows
    /// (deduplicated by id) without disturbing the loaded tail or the cursor,
    /// unless the fresh page shares no post with the rows held. If nothing is
    /// loaded yet this behaves like `load()`. Failures are swallowed so
    /// a periodic refresh never replaces good content with an error screen.
    /// Returns whether the fetch succeeded, so the polling loop can drive its backoff.
    @discardableResult
    public func refresh() async -> Bool {
        guard case .loaded = state else {
            return await load()
        }
        let generation = loadGeneration
        headRequestCount += 1
        let request = headRequestCount
        do {
            let fetch = pending.fetchStarted()
            defer { pending.fetchFinished(fetch) }
            let page = try await loader.loadPage(cursor: nil)
            // Merge into the rows as they are now, so an older page appended while
            // this request was in flight is kept.
            // A response superseded by a newer one still means the network is
            // fine, so it counts as a success for the polling backoff.
            guard generation == loadGeneration, request > appliedHeadRequest,
                  case let .loaded(latest) = state else { return true }
            appliedHeadRequest = request
            if isHolding {
                let previous = known
                let fresh = visible(page.posts, fetch: fetch)
                if previous.isEmpty {
                    startNewPages()
                    cursor = page.cursor
                } else if !connects(page.posts, to: previous), let cursor = page.cursor, let last = fresh.last {
                    gaps[last.id] = cursor
                }
                let merged = Self.merging(fresh, appending: previous)
                arrived = merged
                let copies = Dictionary(merged.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                // Copy only counts and viewer state so held rows keep their measured height.
                var shown = latest
                for index in shown.indices {
                    guard let copy = copies[shown[index].id] else { continue }
                    shown[index].replyCount = copy.replyCount
                    shown[index].repostCount = copy.repostCount
                    shown[index].likeCount = copy.likeCount
                    shown[index].viewerLikeURI = copy.viewerLikeURI
                    shown[index].viewerRepostURI = copy.viewerRepostURI
                }
                if shown != latest { state = .loaded(shown) }
                if merged == shown { arrived = nil }
                recountNewItems()
                onItemsChanged()
                return true
            }
            let held = Set(latest.map(\.id))
            if !page.posts.contains(where: { held.contains($0.id) }) {
                // The rows held (if any) no longer continue from this page, for
                // example after more than a page of new posts: start over from it
                // rather than leave a gap that scrolling could never fill, and
                // drop any older-page fetch still running for the old rows.
                startNewPages()
                cursor = page.cursor
                state = .loaded(Self.merging(visible(page.posts, fetch: fetch), appending: []))
            } else {
                state = .loaded(Self.merging(visible(page.posts, fetch: fetch), appending: latest))
            }
            onItemsChanged()
            return true
        } catch {
            SessionExpiry.reportIfExpired(error)
            // Keep showing the current feed.
            return false
        }
    }

    /// The rows are being replaced: forget any older-page fetch for the old ones.
    private func startNewPages() {
        gaps.removeAll()
        fillingGaps.removeAll()
        pageGeneration += 1
        isLoadingMore = false
    }

    /// Start the periodic refresh loop if it is not already running (idempotent).
    /// The loop is owned by the view model, so it keeps running—and keeps
    /// accumulating the unread count—after the view that started it disappears.
    /// Restarting on a feed that is already loaded merges fresh posts on top
    /// instead of reloading, so older pages the reader scrolled into stay.
    public func startPolling(every interval: Duration) {
        guard pollingTask == nil else { return }
        pollingTask = Task { [weak self] in
            var backoff = PollingBackoff(base: interval)
            let firstOK = await self?.refresh() ?? false
            if firstOK { backoff.recordSuccess() } else { backoff.recordFailure() }
            while !Task.isCancelled {
                try? await Task.sleep(for: backoff.currentInterval)
                if Task.isCancelled { break }
                let ok = await self?.refresh() ?? false
                if ok { backoff.recordSuccess() } else { backoff.recordFailure() }
            }
        }
    }

    /// True while the periodic refresh loop is running.
    public var isPolling: Bool { pollingTask != nil }

    /// Stop the refresh loop. Called when a filter tab is closed.
    public func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    /// Mark every loaded post as seen: the head becomes the unread boundary and the
    /// count drops to zero. Called when the tab is shown.
    public func markSeen() {
        lastSeenTopID = known.first?.id
        unreadCount = 0
    }

    /// Set whether this tab is the selected one. Activating marks it seen so the
    /// active tab never shows a badge for posts the viewer is looking at.
    public func setActive(_ active: Bool) {
        isActive = active
        if active { markSeen() }
    }

    /// Recompute the unread count after the post list changed. On the very first
    /// load (no boundary yet) the existing posts are treated as seen.
    private func onItemsChanged() {
        if lastSeenTopID == nil { lastSeenTopID = known.first?.id }
        if isActive {
            markSeen()
        } else {
            unreadCount = UnreadCounter.unread(ids: known.map(\.id), since: lastSeenTopID)
        }
    }

    /// Concatenate two post lists preserving order while keeping the first
    /// occurrence of each id, so merges never duplicate a row.
    private static func merging(_ head: [PostDisplay], appending tail: [PostDisplay]) -> [PostDisplay] {
        var seen = Set<String>()
        var result: [PostDisplay] = []
        result.reserveCapacity(head.count + tail.count)
        for post in head where seen.insert(post.id).inserted {
            result.append(post)
        }
        for post in tail where seen.insert(post.id).inserted {
            result.append(post)
        }
        return result
    }
}
