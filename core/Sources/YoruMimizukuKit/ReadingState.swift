import Combine

/// Keeps the row order so a removed reading row can resolve to a nearby surviving row.
public struct ReadingPosition: Equatable, Sendable {
    public let rowIDs: [String]
    public let index: Int
    public let offset: Double

    public init(rowIDs: [String], index: Int, offset: Double) {
        self.rowIDs = rowIDs
        self.index = index
        self.offset = offset
    }

    /// At equal distances, prefer the following row over the preceding row.
    public func resolve(in current: [String]) -> Int? {
        guard rowIDs.indices.contains(index) else { return nil }
        let indices = Dictionary(current.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
        for distance in 0..<rowIDs.count {
            if index + distance < rowIDs.count, let found = indices[rowIDs[index + distance]] { return found }
            if index >= distance, let found = indices[rowIDs[index - distance]] { return found }
        }
        return nil
    }

    /// Exclude reposts moved to the head on acceptance so returning does not follow them there.
    func excluding(_ ids: Set<String>) -> ReadingPosition? {
        guard rowIDs.indices.contains(index) else { return nil }
        let target = rowIDs.indices.dropFirst(index).first { !ids.contains(rowIDs[$0]) }
            ?? rowIDs.indices.prefix(index).reversed().first { !ids.contains(rowIDs[$0]) }
        guard let target else { return nil }
        let kept = rowIDs.filter { !ids.contains($0) }
        guard let newIndex = kept.firstIndex(of: rowIDs[target]) else { return nil }
        return ReadingPosition(rowIDs: kept, index: newIndex, offset: offset)
    }
}

@MainActor
public final class ReadingState: ObservableObject {
    @Published public internal(set) var newCount = 0
    /// The saved destination for returning after accepting new items and moving to the head.
    @Published public private(set) var returnPosition: ReadingPosition?
    /// The currently visible reading position, independent of the saved return destination.
    /// Scroll capture must not publish: it would redraw the list on every scroll.
    public var position: ReadingPosition?
    public var focusedID: String?
    /// A nil destination requests the head of the list.
    public let moves = PassthroughSubject<ReadingPosition?, Never>()

    public init() {}

    func showHead(returningTo position: ReadingPosition?) {
        newCount = 0
        returnPosition = position
        self.position = nil
        moves.send(nil)
    }

    public func returnToPosition() {
        guard let target = returnPosition else { return }
        position = target
        returnPosition = nil
        moves.send(target)
    }
}
