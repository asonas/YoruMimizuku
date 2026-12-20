import XCTest
@testable import YoruMimizukuKit

final class SidebarSceneryTests: XCTestCase {
    /// The scenery needs 204pt of spare room under the last item; 203 hides it.
    func testTheSceneryShowsOnlyWithAtLeast204PointsToSpare() {
        XCTAssertTrue(SidebarScenery.isVisible(enabled: true, viewportHeight: 600, contentHeight: 396))
        XCTAssertFalse(SidebarScenery.isVisible(enabled: true, viewportHeight: 600, contentHeight: 397))
    }

    func testTheSceneryStaysHiddenWhenTurnedOff() {
        XCTAssertFalse(SidebarScenery.isVisible(enabled: false, viewportHeight: 900, contentHeight: 100))
    }

    /// A list taller than its viewport scrolls, which leaves nothing to spare.
    func testAnOverflowingListHidesTheScenery() {
        XCTAssertFalse(SidebarScenery.isVisible(enabled: true, viewportHeight: 300, contentHeight: 800))
    }
}
