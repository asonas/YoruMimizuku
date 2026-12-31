import Foundation
import BlueskyCore

/// Loads a page of notifications as UI-ready `NotificationDisplay` values. The app
/// provides the live implementation (authenticated XRPC + mapping); tests inject a
/// stub. Keeps `NotificationsViewModel` free of OS/network concerns.
public protocol NotificationsLoading: Sendable {
    func loadLatest() async throws -> [NotificationGroup]
}

/// Drives the notifications tab: holds the load state machine. `@MainActor`
/// because it is bound to SwiftUI; the network work happens inside the injected
/// loader.
@MainActor
public final class NotificationsViewModel: ObservableObject {
    public enum State: Equatable {
        case idle
        case loading
        case loaded([NotificationGroup])
        case failed(String)

        public var isLoading: Bool {
            if case .loading = self { return true }
            return false
        }
    }

    @Published public private(set) var state: State = .idle
    /// Count of notification groups newer than the last the viewer saw. Drives the
    /// sidebar badge. Always 0 while the tab is active.
    @Published public private(set) var unreadCount = 0

    public let reading = ReadingState()
    private var isHolding = false
    /// The latest merged rows, held separately so arrivals cannot move the reader.
    private var arrived: [NotificationGroup]?
    private var known: [NotificationGroup] { arrived ?? items }

    private var lastSeenTopID: String?
    private var isActive = false
    private var pollingTask: Task<Void, Never>?
    private let loader: NotificationsLoading

    /// Every fetch is numbered so a slower response cannot replace a newer one.
    private var fetchesStarted = 0
    private var appliedFetch = 0

    public init(loader: NotificationsLoading) {
        self.loader = loader
    }

    /// Convenience accessor for the currently loaded notification groups (empty otherwise).
    public var items: [NotificationGroup] {
        if case let .loaded(items) = state { return items }
        return []
    }

    private func startFetch() -> Int {
        fetchesStarted += 1
        return fetchesStarted
    }

    /// Apply `items` from fetch `number` unless a later fetch already applied.
    private func apply(_ items: [NotificationGroup], from number: Int) {
        guard number > appliedFetch else { return }
        appliedFetch = number
        if isHolding, case let .loaded(shown) = state {
            let fresh = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            // Only viewer state can change without changing the held rows' height.
            var updated = shown
            for index in updated.indices {
                if let copy = fresh[updated[index].id], copy.latestCreatedAt == updated[index].latestCreatedAt {
                    updated[index].isRead = copy.isRead
                }
            }
            if updated != shown { state = .loaded(updated) }
            let oldest = items.map(\.latestCreatedAt).min()
            arrived = items + shown.filter { item in
                fresh[item.id] == nil && (oldest.map { item.latestCreatedAt < $0 } ?? true)
            }
            let displayed = Dictionary(shown.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            reading.newCount = items.filter { item in
                displayed[item.id].map { item.latestCreatedAt > $0.latestCreatedAt } ?? true
            }.count
        } else {
            arrived = nil
            reading.newCount = 0
            state = .loaded(items)
        }
        onItemsChanged()
    }

    /// Load the latest notifications, moving through loading -> loaded/failed.
    /// Returns whether the fetch succeeded, so the polling loop can drive its backoff.
    @discardableResult
    public func load() async -> Bool {
        let number = startFetch()
        state = .loading
        do {
            apply(try await loader.loadLatest(), from: number)
            return true
        } catch {
            SessionExpiry.reportIfExpired(error)
            if number > appliedFetch, case .loading = state {
                state = .failed(LoadFailure(error).message)
            }
            return false
        }
    }

    /// Begin holding arrivals after this screen first appears, preserving the reader's rows.
    /// Unvisited tabs still show the latest page; iPad does not opt in.
    public func holdNewItems() { isHolding = true }

    /// Apply held arrivals and remember where the reader can return.
    public func acceptNewItems() async {
        guard case .loaded = state else { await load(); return }
        if reading.newCount == 0 { await refresh() }
        guard reading.newCount > 0, let arrived else { return }
        let byID = Dictionary(arrived.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let moved = Set(items.compactMap { item in
            byID[item.id].flatMap { $0.latestCreatedAt > item.latestCreatedAt ? item.id : nil }
        })
        let position = reading.position?.excluding(moved)
        state = .loaded(arrived)
        self.arrived = nil
        reading.showHead(returningTo: position)
    }

    /// Reload the notifications without flashing the loading state, so a periodic
    /// or manual refresh never replaces good content with a spinner. Failures keep
    /// the current list.
    /// Returns whether the fetch succeeded, so the polling loop can drive its backoff.
    @discardableResult
    public func refresh() async -> Bool {
        guard case .loaded = state else {
            return await load()
        }
        let number = startFetch()
        do {
            apply(try await loader.loadLatest(), from: number)
            return true
        } catch {
            SessionExpiry.reportIfExpired(error)
            // Keep showing the current notifications.
            return false
        }
    }

    /// Start the periodic refresh loop if not already running (idempotent). Owned by
    /// the view model so it survives the view and keeps the badge fresh in the
    /// background.
    public func startPolling(every interval: Duration) {
        guard pollingTask == nil else { return }
        pollingTask = Task { [weak self] in
            var backoff = PollingBackoff(base: interval)
            let firstOK: Bool
            if self?.isHolding == true {
                firstOK = await self?.refresh() ?? false
            } else {
                firstOK = await self?.load() ?? false
            }
            if firstOK { backoff.recordSuccess() } else { backoff.recordFailure() }
            while !Task.isCancelled {
                try? await Task.sleep(for: backoff.currentInterval)
                if Task.isCancelled { break }
                let ok = await self?.refresh() ?? false
                if ok { backoff.recordSuccess() } else { backoff.recordFailure() }
            }
        }
    }

    public func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    /// Mark every loaded notification as seen and reset the badge to zero.
    public func markSeen() {
        lastSeenTopID = known.first?.id
        unreadCount = 0
    }

    /// Set whether this tab is the selected one; activating marks it seen.
    public func setActive(_ active: Bool) {
        isActive = active
        if active { markSeen() }
    }

    /// Recompute the unread count; the first load's notifications are treated as seen.
    private func onItemsChanged() {
        if lastSeenTopID == nil { lastSeenTopID = known.first?.id }
        if isActive {
            markSeen()
        } else {
            unreadCount = UnreadCounter.unread(ids: known.map(\.id), since: lastSeenTopID)
        }
    }
}
