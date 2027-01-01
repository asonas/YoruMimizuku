import Combine
import Foundation

/// Owns one editor's persistence and prevents saves from resurrecting finished drafts.
@MainActor
public final class ComposerDraft: ObservableObject, Identifiable {
    public enum Status: Equatable, Sendable { case none, saved, failed }
    public nonisolated let id: UUID
    public let account: String
    public let composer: ComposerViewModel
    public let videoURL: URL?
    public let missingAttachments: Int
    public var onPosted: (() -> Void)?
    public var onPostedEarlierVersion: (() -> Void)?
    @Published public private(set) var hasSentEarlierVersion = false
    private var submittedContents: Contents?
    public var onDraftLeftBehind: (() -> Void)?

    private struct Contents: Equatable {
        struct Image: Equatable {
            var id: UUID
            var alt: String
            var mimeType: String
        }
        struct Video: Equatable {
            var id: UUID
            var alt: String
        }
        var text: String
        var images: [Image]
        var video: Video?
    }

    private var contents: Contents {
        return Contents(text: composer.text,
                        images: composer.images.map { Contents.Image(id: $0.id, alt: $0.alt, mimeType: $0.mimeType) },
                        video: composer.video.map { Contents.Video(id: $0.id, alt: $0.alt) })
    }

    @Published private var stored: Contents?
    @Published private var failed = false
    private var failedContents: Contents?
    private let store: any DraftStoring
    private let now: @Sendable () -> Date
    private let autosaveDelay: Duration
    private let wait: @Sendable (Duration) async throws -> Void
    private var observation: AnyCancellable?
    private var autosave: Task<Void, Never>?
    private var writing: Task<Bool, Never>?
    private var posting: Task<Void, Never>?
    private var discarding: Task<Bool, Never>?
    private var closing: Task<Bool, Never>?
    public var isClosing: Bool { closing != nil }
    private var ended = false
    private var posted = false
    private var deletionInProgress = false
    private var notified = false
    private let changed: @MainActor () async -> Void
    private let finished: @MainActor (ComposerDraft) -> Void
    private let retired: @MainActor (UUID) -> Void
    private let stranded: @MainActor (ComposerDraft) -> Void

    init(draft: SavedDraft, opened: OpenedDraft?, store: any DraftStoring, submitter: any PostSubmitting,
         now: @escaping @Sendable () -> Date, autosaveDelay: Duration,
         wait: @escaping @Sendable (Duration) async throws -> Void,
         changed: @escaping @MainActor () async -> Void,
         finished: @escaping @MainActor (ComposerDraft) -> Void,
         retired: @escaping @MainActor (UUID) -> Void,
         stranded: @escaping @MainActor (ComposerDraft) -> Void) {
        id = draft.id
        account = draft.account
        composer = ComposerViewModel(submitter: submitter, replyParent: draft.replyParent, quotedPost: draft.quotedPost)
        composer.text = draft.text
        composer.images = draft.images
        composer.video = draft.video
        videoURL = opened?.videoURL
        missingAttachments = opened?.missingAttachments ?? 0
        self.store = store
        self.now = now
        self.autosaveDelay = autosaveDelay
        self.wait = wait
        self.changed = changed
        self.finished = finished
        self.retired = retired
        self.stranded = stranded
        // Even an empty persisted draft must remain discardable.
        stored = opened == nil ? nil : Contents(text: draft.text,
            images: draft.images.map { Contents.Image(id: $0.id, alt: $0.alt, mimeType: $0.mimeType) },
            video: draft.video.map { Contents.Video(id: $0.id, alt: $0.alt) })
        composer.onPosted = { [weak self] in
            guard let self else { return }
            self.posted = true
            if self.contents != self.submittedContents && self.composer.hasUnsavedContent {
                self.hasSentEarlierVersion = true
                self.onPostedEarlierVersion?()
                return
            }
            self.end()
            self.onPosted?()
        }
        observation = composer.objectWillChange.sink { [weak self] in
            // ComposerViewModel publishes exclusively on the main actor, before mutation.
            MainActor.assumeIsolated {
                guard let self else { return }
                self.objectWillChange.send()
                self.scheduleAutosave()
            }
        }
        if opened == nil && composer.hasUnsavedContent { scheduleAutosave() }
    }

    public var status: Status {
        if failed { return .failed }
        return stored != nil && stored == contents ? .saved : .none
    }

    public var hasSavedVersion: Bool { stored != nil }
    public var canDiscard: Bool { composer.hasUnsavedContent || hasSavedVersion }
    private var needsWrite: Bool {
        // An empty editor cannot commit deletion until its submission has an outcome.
        if posting != nil && !posted && !composer.hasUnsavedContent { return false }
        return stored != contents && (composer.hasUnsavedContent || stored != nil)
    }

    private func scheduleAutosave() {
        autosave?.cancel()
        guard !ended, !deletionInProgress else { return }
        autosave = Task {
            do { try await wait(autosaveDelay) } catch { return }
            guard !Task.isCancelled else { return }
            _ = await save()
        }
    }

    public func save() async -> Bool {
        while let writing {
            let result = await writing.value
            if !ended && !deletionInProgress && !result { return false }
        }
        guard !ended, !deletionInProgress else { return true }
        if !needsWrite { failed = false; return true }
        let task = Task { await self.writeUntilCurrent() }
        writing = task
        return await task.value
    }

    private func writeUntilCurrent() async -> Bool {
        defer { writing = nil }
        while !ended && !deletionInProgress {
            let target = contents
            if !needsWrite { failed = false; return true }
            let keepsContent = composer.hasUnsavedContent
            let snapshot = SavedDraft(id: id, account: account, savedAt: now(), text: composer.text,
                                      images: composer.images, video: composer.video,
                                      replyParent: composer.replyParent, quotedPost: composer.quotedPost)
            do {
                if !keepsContent { try await store.delete(id, account: account) }
                else { try await store.save(snapshot) }
                stored = keepsContent ? target : nil
                failed = false
                await changed()
            } catch {
                failedContents = target
                failed = true
                return false
            }
        }
        return true
    }

    public func close() async -> Bool {
        if let closing { return await closing.value }
        objectWillChange.send()
        let task = Task {
            defer { self.objectWillChange.send(); self.closing = nil }
            return await self.closeSession()
        }
        closing = task
        return await task.value
    }

    private func closeSession() async -> Bool {
        if let discarding { return await discarding.value }
        if let posting { await posting.value }
        while !ended {
            guard await save() else { return false }
            if let discarding { return await discarding.value }
            // No suspension between comparing the final contents and ending the session.
            if !needsWrite { end(); retired(id); return true }
        }
        if let writing { _ = await writing.value }
        return true
    }

    private func end() {
        ended = true
        autosave?.cancel()
        autosave = nil
        if !notified {
            notified = true
            finished(self)
        }
    }

    public func abandon() {
        end()
        Task {
            if let writing { _ = await writing.value }
            if let posting { await posting.value }
            if let discarding { _ = await discarding.value }
            await changed()
            retired(id)
        }
    }

    public func discard() async -> Bool {
        if let discarding { return await discarding.value }
        if let posting { await posting.value }
        guard !ended else { return true }
        deletionInProgress = true
        autosave?.cancel()
        let task = Task { () -> Bool in
            defer { self.discarding = nil; self.deletionInProgress = false }
            if let writing { _ = await writing.value }
            do {
                try await store.delete(id, account: account)
                stored = nil
                failed = false
                end()
                await changed()
                retired(id)
                return true
            } catch {
                deletionInProgress = false
                scheduleAutosave()
                return false
            }
        }
        discarding = task
        return await task.value
    }

    public func submit() async {
        guard closing == nil else { return }
        if let posting { await posting.value; return }
        guard !ended, !deletionInProgress else { return }
        hasSentEarlierVersion = false
        posted = false
        let task = Task {
            submittedContents = contents
            let text = composer.text
            let images = composer.images
            let video = composer.video
            await composer.submit()
            if !posted && !composer.hasUnsavedContent {
                composer.text = text
                composer.images = images
                composer.video = video
            }
            if posted && !hasSentEarlierVersion {
                if let writing { _ = await writing.value }
                do {
                    try await store.delete(id, account: account)
                    stored = nil
                } catch { onDraftLeftBehind?() }
                await changed()
                retired(id)
            }
            posting = nil
        }
        posting = task
        await task.value
    }

    /// Preserve an editor whose window vanished even when persistence is unavailable.
    public func leave() async {
        if let posting { await posting.value }
        if !(await close()) { stranded(self) }
    }

    func settle() async -> Bool {
        if posted, let posting { await posting.value }
        if let discarding { _ = await discarding.value }
        return await save()
    }

    var needsSettling: Bool {
        writing != nil || (posted && posting != nil) || discarding != nil || (!ended && needsWrite)
    }

    var isStalled: Bool {
        failed && failedContents == contents && writing == nil &&
            !(posted && posting != nil) && discarding == nil
    }
}
