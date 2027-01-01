import Combine
import Foundation

/// One account's drafts, shared by its windows.
@MainActor
public final class AccountDrafts: ObservableObject {
    public let account: String
    @Published public private(set) var listing = DraftListing()
    @Published public private(set) var isListUnavailable = false
    @Published public private(set) var openIDs: Set<UUID> = []
    /// Retains editors whose windows vanished before a successful save.
    @Published public private(set) var stranded: ComposerDraft?

    private let store: any DraftStoring
    private let now: @Sendable () -> Date
    private let autosaveDelay: Duration
    private let wait: @Sendable (Duration) async throws -> Void
    private let makeSubmitter: @MainActor (String) -> any PostSubmitting
    private var opened: [UUID: ComposerDraft] = [:]
    private var retiring: [UUID: ComposerDraft] = [:]
    private var strandedQueue: [ComposerDraft] = []
    private var deleting: [UUID: Task<Bool, Error>] = [:]
    private var opening: [UUID: Task<ComposerDraft, Error>] = [:]
    private var reloadGeneration = 0

    init(account: String, store: any DraftStoring, now: @escaping @Sendable () -> Date,
         autosaveDelay: Duration, wait: @escaping @Sendable (Duration) async throws -> Void,
         makeSubmitter: @escaping @MainActor (String) -> any PostSubmitting) {
        self.account = account
        self.store = store
        self.now = now
        self.autosaveDelay = autosaveDelay
        self.wait = wait
        self.makeSubmitter = makeSubmitter
    }

    public func reload() async {
        reloadGeneration += 1
        let generation = reloadGeneration
        do {
            let result = try await store.list(account: account)
            guard generation == reloadGeneration else { return }
            listing = result
            isListUnavailable = false
        } catch {
            guard generation == reloadGeneration else { return }
            isListUnavailable = true
        }
    }

    public func compose(replyTo: PostDisplay? = nil, quoting: PostDisplay? = nil, text: String = "") -> ComposerDraft {
        make(SavedDraft(account: account, savedAt: now(), text: text, replyParent: replyTo, quotedPost: quoting), opened: nil)
    }

    private func make(_ draft: SavedDraft, opened: OpenedDraft?) -> ComposerDraft {
        let model = ComposerDraft(draft: draft, opened: opened, store: store, submitter: makeSubmitter(account),
            now: now, autosaveDelay: autosaveDelay, wait: wait,
            changed: { [weak self] in await self?.reload() },
            finished: { [weak self] model in
                guard let self else { return }
                self.opened[model.id] = nil
                self.openIDs.remove(model.id)
                self.strandedQueue.removeAll { $0.id == model.id }
                if self.stranded?.id == model.id { self.stranded = self.strandedQueue.first }
                self.retiring[model.id] = model
                Task { await self.reload() }
            },
            retired: { [weak self] id in self?.retiring[id] = nil },
            stranded: { [weak self] model in
                guard let self else { return }
                self.opened[model.id] = nil
                self.openIDs.remove(model.id)
                if !self.strandedQueue.contains(where: { $0.id == model.id }) { self.strandedQueue.append(model) }
                self.stranded = self.strandedQueue.first
            })
        self.opened[model.id] = model
        openIDs.insert(model.id)
        return model
    }

    public func open(_ id: UUID) async throws -> ComposerDraft? {
        guard !openIDs.contains(id), retiring[id] == nil,
              !strandedQueue.contains(where: { $0.id == id }) else { return nil }
        if let deletion = deleting[id] { _ = try await deletion.value }
        guard !openIDs.contains(id), retiring[id] == nil,
              !strandedQueue.contains(where: { $0.id == id }) else { return nil }
        openIDs.insert(id)
        let task = Task {
            defer { opening[id] = nil }
            do {
                let opened = try await store.read(id, account: account)
                guard opened.draft.id == id, opened.draft.account == account else { throw CocoaError(.fileReadCorruptFile) }
                return make(opened.draft, opened: opened)
            } catch {
                openIDs.remove(id)
                throw error
            }
        }
        opening[id] = task
        return try await task.value
    }

    public func discard(_ summary: DraftSummary) async throws -> Bool {
        let id = summary.id
        guard !openIDs.contains(id), retiring[id] == nil, deleting[id] == nil,
              !strandedQueue.contains(where: { $0.id == id }) else { return false }
        let task = Task { () throws -> Bool in
            defer { deleting[id] = nil }
            let current = try await store.list(account: account)
            guard current.drafts.first(where: { $0.id == id })?.savedAt == summary.savedAt else { return false }
            try await store.delete(id, account: account)
            await reload()
            return true
        }
        deleting[id] = task
        return try await task.value
    }

    public func takeStranded() -> ComposerDraft? {
        guard !strandedQueue.isEmpty else { return nil }
        let model = strandedQueue.removeFirst()
        stranded = strandedQueue.first
        opened[model.id] = model
        openIDs.insert(model.id)
        return model
    }

    func settle(excluding excluded: Set<UUID> = []) async -> [ComposerDraft] {
        var failures: [ComposerDraft] = []
        repeat {
            for task in Array(opening.values) { _ = try? await task.value }
            let models = Array(opened.values) + Array(retiring.values) + strandedQueue
            let skipped = excluded.union(failures.map(\.id))
            for model in models where !skipped.contains(model.id) {
                if !(await model.settle()) { failures.append(model) }
            }
            for task in Array(deleting.values) { _ = try? await task.value }
        } while needsSettling(excluding: excluded.union(failures.map(\.id)))
        return failures
    }

    func needsSettling(excluding excluded: Set<UUID>) -> Bool {
        !opening.isEmpty || !deleting.isEmpty ||
            (Array(opened.values) + Array(retiring.values) + strandedQueue)
                .contains { !excluded.contains($0.id) && $0.needsSettling }
    }

    var needsSettling: Bool {
        !opening.isEmpty || !deleting.isEmpty ||
            (Array(opened.values) + Array(retiring.values) + strandedQueue).contains { $0.needsSettling }
    }
}

/// Every account's drafts, for the whole app.
@MainActor
public final class DraftCenter {
    private let store: any DraftStoring
    private let now: @Sendable () -> Date
    private let autosaveDelay: Duration
    private let wait: @Sendable (Duration) async throws -> Void
    private let makeSubmitter: @MainActor (String) -> any PostSubmitting
    private var accounts: [String: AccountDrafts] = [:]

    public init(store: any DraftStoring, now: @escaping @Sendable () -> Date = Date.init,
                autosaveDelay: Duration = .milliseconds(450),
                wait: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
                makeSubmitter: @escaping @MainActor (String) -> any PostSubmitting) {
        self.store = store
        self.now = now
        self.autosaveDelay = autosaveDelay
        self.wait = wait
        self.makeSubmitter = makeSubmitter
    }

    public func drafts(for account: String) -> AccountDrafts {
        if let drafts = accounts[account] { return drafts }
        let drafts = AccountDrafts(account: account, store: store, now: now, autosaveDelay: autosaveDelay,
                                   wait: wait, makeSubmitter: makeSubmitter)
        accounts[account] = drafts
        return drafts
    }

    public var needsSettling: Bool { accounts.values.contains { $0.needsSettling } }

    public func settle() async -> [ComposerDraft] {
        var failures: [ComposerDraft] = []
        repeat {
            for drafts in Array(accounts.values) {
                failures += await drafts.settle(excluding: Set(failures.map(\.id)))
            }
        } while accounts.values.contains { $0.needsSettling(excluding: Set(failures.map(\.id))) }
        return failures
    }
}
