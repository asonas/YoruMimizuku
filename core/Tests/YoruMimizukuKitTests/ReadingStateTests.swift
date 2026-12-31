import XCTest
@testable import YoruMimizukuKit

final class ReadingStateTests: XCTestCase {
    func testResolvePreservesRowAndPrefersFollowingRowOnTie() {
        let position = ReadingPosition(rowIDs: ["a", "b", "c"], index: 1, offset: -5)
        XCTAssertEqual(position.resolve(in: ["x", "a", "b", "c"]), 2)
        XCTAssertEqual(position.resolve(in: ["a", "c"]), 1)
        XCTAssertNil(position.resolve(in: ["x"]))
        XCTAssertEqual(position.excluding(["b"])?.rowIDs, ["a", "c"])
        XCTAssertEqual(position.excluding(["b"])?.index, 1)
    }

    func testExcludingPrefersFollowingRowsThenPreviousAndPreservesOffset() {
        let position = ReadingPosition(rowIDs: ["a", "b", "c", "d"], index: 1, offset: -7)
        XCTAssertEqual(position.excluding(["b", "c"]),
                       ReadingPosition(rowIDs: ["a", "d"], index: 1, offset: -7))
        XCTAssertEqual(position.excluding(["b", "c", "d"]),
                       ReadingPosition(rowIDs: ["a"], index: 0, offset: -7))
        XCTAssertNil(position.excluding(["a", "b", "c", "d"]))
    }

    @MainActor
    func testShowHeadAndReturnMoveExactlyOnceEach() {
        let state = ReadingState()
        let position = ReadingPosition(rowIDs: ["a"], index: 0, offset: -2)
        state.position = position
        state.newCount = 3
        var moves: [ReadingPosition?] = []
        let subscription = state.moves.sink { moves.append($0) }
        state.showHead(returningTo: position)
        XCTAssertNil(state.position)
        XCTAssertEqual(state.returnPosition, position)
        XCTAssertEqual(state.newCount, 0)
        state.returnToPosition()
        XCTAssertEqual(state.position, position)
        XCTAssertNil(state.returnPosition)
        state.returnToPosition()
        XCTAssertEqual(moves.count, 2)
        XCTAssertNil(moves[0])
        XCTAssertEqual(moves[1], position)
        withExtendedLifetime(subscription) {}
    }
}
