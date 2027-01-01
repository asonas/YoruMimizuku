import XCTest
@testable import YoruMimizukuKit

private struct DraftOverlapContents: Equatable, CustomStringConvertible {
    let text: String
    let images: [ComposeImage]
    var isBlank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && images.isEmpty }
    var description: String { "\(text.debugDescription), images=\(images.map { "\($0.id)/\($0.alt)" })" }

    init(_ draft: SavedDraft) {
        text = draft.text
        images = draft.images
    }

    @MainActor
    init(_ composer: ComposerViewModel) {
        text = composer.text
        images = composer.images
    }
}

@MainActor
private final class DraftOverlapOutside {
    struct Answer {
        let name: String
        let resume: () -> Void
    }

    struct Timer {
        let id: UUID
        let continuation: CheckedContinuation<Void, Error>
    }

    var running = 0
    var waiting: [Answer] = []
    var timers: [Timer] = []
    var failing = false
    var postFails = false
    var dead = false
    var posts: [PostDraft] = []

    func gate(_ name: String) async throws {
        if dead { throw CancellationError() }
        await withCheckedContinuation { continuation in
            waiting.append(Answer(name: name, resume: { continuation.resume() }))
        }
        if dead { throw CancellationError() }
    }

    func storeStep(_ operation: DraftTestDisk.Operation) async throws {
        try await gate(operation.rawValue)
        if failing { throw CocoaError(.fileWriteUnknown) }
    }

    func sleep() async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                if Task.isCancelled || dead {
                    continuation.resume(throwing: CancellationError())
                } else {
                    timers.append(Timer(id: id, continuation: continuation))
                }
            }
        } onCancel: {
            Task { @MainActor in
                guard let index = self.timers.firstIndex(where: { $0.id == id }) else { return }
                self.timers.remove(at: index).continuation.resume(throwing: CancellationError())
            }
        }
    }

    func fireTimers() {
        let pending = timers
        timers = []
        for timer in pending { timer.continuation.resume() }
    }

    func stop() {
        dead = true
        let pending = waiting
        waiting = []
        for answer in pending { answer.resume() }
        fireTimers()
    }
}

@MainActor
private final class DraftOverlapSubmitter: PostSubmitting {
    let outside: DraftOverlapOutside

    init(outside: DraftOverlapOutside) {
        self.outside = outside
    }

    func submit(_ draft: PostDraft) async throws -> PostResult {
        try await outside.gate("post")
        if outside.postFails { throw CocoaError(.fileWriteUnknown) }
        outside.posts.append(draft)
        return PostResult(uri: "at://posted", cid: "cid")
    }
}

@MainActor
private final class DraftOverlapTrack {
    enum End { case none, discarded, posted, abandoned }
    let draft: ComposerDraft
    var end = End.none
    var leftBehind = false
    // The user confirmed the discard, so the draft may already be gone.
    var discarding = false
    var seen: DraftOverlapContents { DraftOverlapContents(draft.composer) }

    init(_ draft: ComposerDraft) { self.draft = draft }
}

@MainActor
private final class DraftOverlapWindow {
    enum Alert { case none, closeFailed, confirmDiscard }
    let account: String
    var composer: ComposerDraft?
    var alert = Alert.none
    var opening: Task<Void, Never>?

    init(_ account: String) { self.account = account }
}

private enum DraftOverlapAction {
    case answer, failure, timers, quit, rebuild
    case type, clear, image, alt, removeImage, submit, close, askDiscard

    init(roll: Int) {
        switch roll {
        case 0..<34: self = .answer
        case 34..<40: self = .failure
        case 40..<47: self = .timers
        case 47..<51: self = .quit
        case 51..<54: self = .rebuild
        case 54..<68: self = .type
        case 68..<71: self = .clear
        case 71..<74: self = .image
        case 74..<76: self = .alt
        case 76..<78: self = .removeImage
        case 78..<88: self = .submit
        case 88..<96: self = .close
        default: self = .askDiscard
        }
    }
}

@MainActor
private final class DraftOverlapClock {
    var tick = 0.0

    func now() -> Date {
        tick += 1
        return Date(timeIntervalSince1970: tick)
    }
}

/// Models overlapping actions in two windows, following ComposerView and MainWindowView
/// rules for disabled actions and the actions each alert allows.
@MainActor
private final class DraftOverlapWorld {
    var outside: DraftOverlapOutside
    var disk: DraftTestDisk
    var center: DraftCenter
    var windows = [DraftOverlapWindow("a"), DraftOverlapWindow("a")]
    var tracks: [UUID: DraftOverlapTrack] = [:]
    var trackOrder: [UUID] = []
    var closed: [UUID: DraftOverlapContents] = [:]
    var rowDiscards: [UUID: Int] = [:]
    var random: DraftTestRandom
    var serial = 0
    var log: [String] = []
    var problems: [String] = []
    var quitting = false
    var quitAlert = false
    private let clock: DraftOverlapClock

    init(seed: UInt64) {
        random = DraftTestRandom(seed: seed)
        let outside = DraftOverlapOutside()
        self.outside = outside
        let clock = DraftOverlapClock()
        self.clock = clock
        disk = DraftTestDisk(step: outside.storeStep)
        center = Self.makeCenter(disk: disk, outside: outside, clock: clock)
    }

    private static func makeCenter(disk: DraftTestDisk, outside: DraftOverlapOutside,
                                   clock: DraftOverlapClock) -> DraftCenter {
        return DraftCenter(
            store: disk,
            now: {
                MainActor.assumeIsolated {
                    clock.now()
                }
            },
            wait: { _ in try await outside.sleep() },
            makeSubmitter: { _ in DraftOverlapSubmitter(outside: outside) }
        )
    }

    func fail(_ problem: String) {
        if problems.count < 3 { problems.append(problem) }
    }

    func note(_ action: String) { log.append(action) }
    func name(_ id: UUID) -> String { String(id.uuidString.prefix(6)) }
    func drafts(_ window: DraftOverlapWindow) -> AccountDrafts { center.drafts(for: window.account) }
    func isLive(_ draft: ComposerDraft) -> Bool { center.drafts(for: draft.account).openIDs.contains(draft.id) }
    var orderedTracks: [DraftOverlapTrack] { trackOrder.compactMap { tracks[$0] } }

    func track(_ draft: ComposerDraft) -> DraftOverlapTrack {
        if let existing = tracks[draft.id], existing.draft === draft { return existing }
        let tracked = DraftOverlapTrack(draft)
        if tracks[draft.id] == nil { trackOrder.append(draft.id) }
        tracks[draft.id] = tracked
        return tracked
    }

    func present(_ draft: ComposerDraft, in window: DraftOverlapWindow) {
        let tracked = track(draft)
        closed[draft.id] = nil
        draft.onPosted = { [weak window, weak draft, weak tracked] in
            guard let tracked, let draft else { return }
            tracked.end = .posted
            if let window, window.composer === draft {
                window.composer = nil
                window.alert = .none
            }
        }
        draft.onDraftLeftBehind = { [weak tracked] in tracked?.leftBehind = true }
        window.composer = draft
        window.alert = .none
    }

    func reopenStranded(_ window: DraftOverlapWindow) {
        guard window.composer == nil, let draft = drafts(window).takeStranded() else { return }
        note("reopen \(name(draft.id))")
        present(draft, in: window)
    }

    func act() {
        let index = Int.random(in: windows.indices, using: &random)
        let window = windows[index]
        let roll = Int.random(in: 0..<100, using: &random)
        var action = DraftOverlapAction(roll: roll)
        // With no waiting answer, use this turn to toggle store failures.
        if action == .answer && outside.waiting.isEmpty { action = .failure }
        switch action {
        case .answer: answer()
        case .failure: changeFailure()
        case .timers: fireTimers()
        case .quit: quit()
        case .rebuild: rebuild(index)
        default:
            guard let draft = window.composer else {
                if roll < 74 { compose(window) }
                else { selectRow(window, opening: roll < 90) }
                return
            }
            guard isLive(draft) else { return }
            switch window.alert {
            case .closeFailed: answerFailedClose(window, abandon: roll >= 85)
            case .confirmDiscard: answerDiscard(window, discard: roll >= 70)
            case .none: edit(action, draft: draft, window: window)
            }
        }
    }

    func answer() {
        let index = Int.random(in: outside.waiting.indices, using: &random)
        let pending = outside.waiting.remove(at: index)
        if pending.name == "post" { outside.postFails = Int.random(in: 0..<100, using: &random) < 40 }
        let fails = pending.name == "post" ? outside.postFails : outside.failing
        note("answer \(pending.name) fails=\(fails)")
        pending.resume()
    }

    func changeFailure() {
        outside.failing = Int.random(in: 0..<3, using: &random) == 0
        note("failing \(outside.failing)")
    }

    func fireTimers() {
        note("timers")
        outside.fireTimers()
    }

    func rebuild(_ index: Int) {
        let window = windows[index]
        let old = window.composer
        window.opening?.cancel()
        let switching = Int.random(in: 0..<3, using: &random) == 0
        let account = switching ? (window.account == "a" ? "b" : "a") : window.account
        note("rebuild w\(index) \(window.account)->\(account)")
        let fresh = DraftOverlapWindow(account)
        windows[index] = fresh
        if let old { perform { await old.leave() } }
        reload(fresh)
    }

    func reload(_ window: DraftOverlapWindow) {
        perform {
            await self.drafts(window).reload()
            if self.windows.contains(where: { $0 === window }) { self.reopenStranded(window) }
        }
    }

    func compose(_ window: DraftOverlapWindow) {
        let draft = drafts(window).compose()
        note("compose \(name(draft.id))")
        present(draft, in: window)
    }

    func selectRow(_ window: DraftOverlapWindow, opening: Bool) {
        let account = drafts(window)
        let shown = account.listing.drafts.filter { !account.openIDs.contains($0.id) }
        guard let row = shown.randomElement(using: &random) else {
            note("reload")
            perform { await account.reload() }
            return
        }
        if opening { open(row, in: window) }
        else { discardRow(row, from: window) }
    }

    func open(_ row: DraftSummary, in window: DraftOverlapWindow) {
        note("open \(name(row.id))")
        window.opening?.cancel()
        let mine = center
        let target = drafts(window)
        window.opening = perform {
            guard let draft = try? await target.open(row.id), mine === self.center else { return }
            if let known = self.closed[row.id], known != DraftOverlapContents(draft.composer) {
                self.fail("opened \(self.name(row.id)) as \(DraftOverlapContents(draft.composer)), want \(known)")
            }
            guard !Task.isCancelled, window.composer == nil else {
                _ = self.track(draft)
                self.closed[row.id] = nil
                await draft.leave()
                return
            }
            self.present(draft, in: window)
        }
    }

    func discardRow(_ row: DraftSummary, from window: DraftOverlapWindow) {
        note("discardRow \(name(row.id))")
        let mine = center
        let target = drafts(window)
        rowDiscards[row.id, default: 0] += 1
        perform {
            let gone = (try? await target.discard(row)) == true
            guard mine === self.center else { return }
            self.rowDiscards[row.id, default: 0] -= 1
            self.note("rowresult \(self.name(row.id)) \(gone)")
            if gone {
                if let known = self.closed[row.id], known.text != row.text {
                    self.fail("discarded \(known), the list showed \(row.text)")
                }
                self.tracks[row.id]?.end = .discarded
                self.closed[row.id] = nil
            }
        }
    }

    func answerFailedClose(_ window: DraftOverlapWindow, abandon: Bool) {
        guard let draft = window.composer else { return }
        window.alert = .none
        note("\(abandon ? "abandon" : "continue") \(name(draft.id))")
        if abandon {
            tracks[draft.id]?.end = .abandoned
            draft.abandon()
            window.composer = nil
        }
    }

    func answerDiscard(_ window: DraftOverlapWindow, discard: Bool) {
        guard let draft = window.composer, let tracked = tracks[draft.id] else { return }
        window.alert = .none
        note("\(discard ? "discard" : "keep") \(name(draft.id))")
        guard discard else { return }
        tracked.discarding = true
        perform {
            if await draft.discard() {
                tracked.end = .discarded
                if window.composer === draft { window.composer = nil }
            } else {
                tracked.discarding = false
            }
        }
    }

    func edit(_ action: DraftOverlapAction, draft: ComposerDraft, window: DraftOverlapWindow) {
        switch action {
        case .type: type(draft)
        case .clear: clear(draft)
        case .image: addImage(draft)
        case .alt: changeAlt(draft)
        case .removeImage: removeImage(draft)
        case .submit: submit(draft)
        case .close: close(draft, in: window)
        default: askDiscard(draft, in: window)
        }
    }

    func type(_ draft: ComposerDraft) {
        serial += 1
        draft.composer.text += "#\(serial);"
        note("type \(name(draft.id)) #\(serial)")
    }

    func clear(_ draft: ComposerDraft) {
        draft.composer.text = ""
        note("clear \(name(draft.id))")
    }

    func addImage(_ draft: ComposerDraft) {
        guard draft.composer.canAddImage else { return }
        draft.composer.images.append(ComposeImage(data: Data([1]), mimeType: "image/png"))
        note("image \(name(draft.id))")
    }

    func changeAlt(_ draft: ComposerDraft) {
        guard !draft.composer.images.isEmpty else { return }
        serial += 1
        draft.composer.images[0].alt = "alt\(serial)"
        note("alt \(name(draft.id))")
    }

    func removeImage(_ draft: ComposerDraft) {
        guard !draft.composer.images.isEmpty else { return }
        draft.composer.images.removeFirst()
        note("removeImage \(name(draft.id))")
    }

    func submit(_ draft: ComposerDraft) {
        guard draft.composer.canSubmit, !draft.isClosing else { return }
        note("submit \(name(draft.id)) \(DraftOverlapContents(draft.composer))")
        perform { await draft.submit() }
    }

    func close(_ draft: ComposerDraft, in window: DraftOverlapWindow) {
        guard !draft.composer.isSubmitting, !draft.isClosing else { return }
        note("close \(name(draft.id)) \(DraftOverlapContents(draft.composer))")
        perform {
            if await draft.close() {
                if window.composer === draft {
                    window.composer = nil
                    window.alert = .none
                }
            } else if window.composer === draft {
                window.alert = .closeFailed
            }
        }
    }

    func askDiscard(_ draft: ComposerDraft, in window: DraftOverlapWindow) {
        guard !draft.composer.isSubmitting, !draft.isClosing, draft.canDiscard else { return }
        note("askDiscard \(name(draft.id))")
        window.alert = .confirmDiscard
    }

    func quit() {
        if quitAlert {
            quitAlert = false
            if Bool.random(using: &random) {
                note("quit-continue")
                quitting = false
            } else {
                note("quit-anyway")
                restart(checkingEverything: false)
            }
            return
        }
        guard !quitting else { return }
        guard center.needsSettling else {
            note("quit at once")
            restart(checkingEverything: true)
            return
        }
        quitting = true
        note("quit waits")
        let mine = center
        perform {
            let remaining = await mine.settle()
            guard mine === self.center else { return }
            if remaining.isEmpty {
                self.note("quit done")
                self.restart(checkingEverything: true)
            } else {
                self.note("quit asks \(remaining.count)")
                self.quitAlert = true
            }
        }
    }

    func restart(checkingEverything: Bool) {
        if checkingEverything {
            for tracked in orderedTracks where tracked.end == .none || (tracked.end == .posted && !tracked.leftBehind) {
                let id = tracked.draft.id
                let kept = disk.drafts[id].map(DraftOverlapContents.init)
                if tracked.end == .posted {
                    if kept != nil { fail("posted \(name(id)) is still a draft after quitting") }
                } else if tracked.seen.isBlank {
                    if !tracked.draft.composer.isSubmitting, let kept, !kept.isBlank {
                        fail("emptied \(name(id)) came back as \(kept) after quitting")
                    }
                // A confirmed discard may already have removed the draft.
                } else if kept != tracked.seen && !((tracked.discarding || rowDiscards[id, default: 0] > 0) && kept == nil) {
                    fail("quitting kept \(describe(kept)) of \(name(id)), want \(tracked.seen)")
                }
            }
        }
        let accounts = windows.map(\.account)
        rowDiscards = [:]
        tracks = [:]
        trackOrder = []
        closed = disk.drafts.mapValues(DraftOverlapContents.init)
        outside.stop()
        outside = DraftOverlapOutside()
        // Old operations keep their old gate; the next process sees only committed records.
        let records = disk.drafts
        disk = DraftTestDisk(step: outside.storeStep)
        disk.drafts = records
        center = Self.makeCenter(disk: disk, outside: outside, clock: clock)
        windows = accounts.map(DraftOverlapWindow.init)
        quitting = false
        quitAlert = false
        for window in windows { reload(window) }
    }

    func collect() {
        for window in windows { reopenStranded(window) }
        for draft in windows.compactMap(\.composer) where draft.status == .saved {
            guard let tracked = tracks[draft.id], tracked.end == .none, !tracked.discarding, isLive(draft) else { continue }
            let kept = disk.drafts[draft.id].map(DraftOverlapContents.init)
            if kept != tracked.seen { fail("\(name(draft.id)) says saved as \(tracked.seen), disk has \(describe(kept))") }
        }
        if outside.posts.contains(where: { $0.text.isEmpty && $0.images.isEmpty }) {
            fail("sent an empty post")
        }
    }

    func breathe(_ turns: Int = 14) async {
        for _ in 0..<turns { await Task.yield() }
    }

    func finish() async {
        note("-- drain")
        outside.failing = false
        outside.postFails = false
        await drain()
        if !problems.isEmpty { return }
        for draft in windows.compactMap(\.composer) where isLive(draft) && !DraftOverlapContents(draft.composer).isBlank && draft.status != .saved {
            if draft.status != .failed { fail("\(name(draft.id)) is not saved, and the composer does not say so") }
            saveAfterRecovery(draft)
        }
        await drain()
        if !problems.isEmpty { return }
        for _ in 0..<8 where ["a", "b"].contains(where: { center.drafts(for: $0).stranded != nil }) {
            for (index, window) in windows.enumerated() {
                let old = window.composer
                let account = ["a", "b"].first { center.drafts(for: $0).stranded != nil } ?? window.account
                windows[index] = DraftOverlapWindow(account)
                if let old { perform { await old.leave() } }
            }
            await drain()
            if !problems.isEmpty { return }
        }
        if ["a", "b"].contains(where: { center.drafts(for: $0).stranded != nil }) { fail("an unsaved draft never comes back") }
        for draft in windows.compactMap(\.composer) where isLive(draft) {
            saveAfterRecovery(draft)
        }
        await drain()
        if !problems.isEmpty { return }
        await compare()
    }

    private func saveAfterRecovery(_ draft: ComposerDraft) {
        perform {
            // The first try may join a write that failed before the store recovered.
            if !(await draft.save()) { _ = await draft.save() }
        }
    }

    @discardableResult
    func perform(_ work: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let current = outside
        current.running += 1
        return Task {
            defer { current.running -= 1 }
            await work()
        }
    }

    // An editor that says it failed waits for the user.
    var unsettled: [ComposerDraft] {
        ["a", "b"].flatMap { center.drafts(for: $0).pendingModels }.filter { $0.status != .failed }
    }

    // Each await passes through a shared thread and may be late. Only state proves completion;
    // the time limit in drain() catches work that never starts.
    var isBusy: Bool {
        outside.running > 0 || !outside.waiting.isEmpty || !outside.timers.isEmpty ||
            !unsettled.isEmpty
    }

    private func drain() async {
        quitAlert = false
        quitting = false
        let clock = ContinuousClock()
        var lastArrival = clock.now
        var answers = 0
        collect()
        while isBusy {
            if !outside.waiting.isEmpty {
                outside.waiting.removeFirst().resume()
                answers += 1
                lastArrival = clock.now
            } else if !outside.timers.isEmpty {
                outside.fireTimers()
                lastArrival = clock.now
            }
            await breathe()
            if quitAlert {
                quitAlert = false
                quitting = false
            }
            collect()
            if !problems.isEmpty { return }
            if !isBusy { break }
            let reason: String?
            if answers > 600 { reason = "more than 600 answers" }
            else if lastArrival.duration(to: clock.now) > .seconds(10) { reason = "no arrival for ten seconds" }
            else { reason = nil }
            if let reason {
                fail("never settles: \(reason); answers=\(outside.waiting.map(\.name)) timers=\(outside.timers.count) running=\(outside.running) unsettled=\(unsettled.map { name($0.id) })")
                return
            }
        }
    }

    private func describe(_ contents: DraftOverlapContents?) -> String { contents?.description ?? "nothing" }

    private func compare() async {
        var shown: [UUID: ComposerDraft] = [:]
        for draft in windows.compactMap(\.composer) {
            if shown[draft.id] != nil { fail("two windows edit \(name(draft.id))") }
            shown[draft.id] = draft
        }
        var wanted = closed
        for tracked in orderedTracks {
            let id = tracked.draft.id
            let open = isLive(tracked.draft)
            if open != (shown[id] != nil) { fail("\(name(id)) open=\(open), shown=\(shown[id] != nil)") }
            switch tracked.end {
            case .discarded: wanted[id] = nil
            case .posted: wanted[id] = tracked.leftBehind ? disk.drafts[id].map(DraftOverlapContents.init) : nil
            case .abandoned: wanted[id] = disk.drafts[id].map(DraftOverlapContents.init)
            case .none:
                if tracked.seen.isBlank {
                    let kept = disk.drafts[id].map(DraftOverlapContents.init)
                    if let kept, !kept.isBlank { fail("emptied \(name(id)) kept \(kept)") }
                    wanted[id] = kept
                } else {
                    wanted[id] = tracked.seen
                }
            }
        }
        let have = disk.drafts.mapValues(DraftOverlapContents.init)
        let ids = Set(wanted.keys).union(have.keys).sorted { $0.uuidString < $1.uuidString }
        for id in ids where wanted[id] != have[id] {
            fail("disk has \(describe(have[id])) for \(name(id)), want \(describe(wanted[id])) end=\(tracks[id].map { String(describing: $0.end) } ?? "closed")")
        }
        for account in ["a", "b"] {
            let drafts = center.drafts(for: account)
            let clock = ContinuousClock()
            let started = clock.now
            while true {
                perform { await drafts.reload() }
                await drain()
                if !problems.isEmpty { return }
                let listed = Set(drafts.listing.drafts.map(\.id))
                let stored = Set(disk.drafts.values.filter { $0.account == account }.map(\.id))
                if listed == stored { break }
                if started.duration(to: clock.now) >= .seconds(10) {
                    fail("the list of \(account) shows \(listed.count) of \(stored.count)")
                    break
                }
            }
        }
        outside.stop()
    }
}

@MainActor
final class DraftOverlapTests: XCTestCase {
    func testOverlappingActionsKeepEveryDraft() async {
        // These seeds notice a draft opened while the list or a post deletes it, rare at about one seed in 200.
        // Widen this range when the drafts code changes.
        let seeds: ClosedRange<UInt64> = 200...330
        // IDs are random and settle() visits product dictionaries, so a seed can still take different paths.
        var badSeeds = 0
        for seed in seeds {
            let world = DraftOverlapWorld(seed: seed)
            for _ in 0..<60 {
                world.act()
                let turns = Int.random(in: 0..<3, using: &world.random) == 0 ? 2 : 14
                await world.breathe(turns)
                world.collect()
                if !world.problems.isEmpty { break }
            }
            if world.problems.isEmpty {
                await world.breathe()
                await world.finish()
            }
            if !world.problems.isEmpty {
                badSeeds += 1
                XCTFail("seed=\(seed): \(world.problems.joined(separator: " | "))\n\(world.log.suffix(45).joined(separator: "\n"))")
                world.outside.stop()
                if badSeeds == 3 { break }
            }
        }
    }
}
