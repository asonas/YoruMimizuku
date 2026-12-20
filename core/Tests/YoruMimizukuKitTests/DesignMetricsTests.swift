import XCTest
@testable import YoruMimizukuKit

final class DesignMetricsTests: XCTestCase {
    // Values must equal today's magic numbers: this is a rename, not a redesign.
    func testConstantsMatchCurrentMagicNumbers() {
        XCTAssertEqual(DesignMetrics.actionBarTopGap, 6)
        XCTAssertEqual(DesignMetrics.actionBarItemSpacing, 26)
        XCTAssertEqual(DesignMetrics.mediaTopGap, 3)
        XCTAssertEqual(DesignMetrics.gridGutter, 5)
        XCTAssertEqual(DesignMetrics.gridTileHeight, 140)
        XCTAssertEqual(DesignMetrics.thumbnailCornerRadius, 10)
    }

    func testDensityDependentValues() {
        XCTAssertEqual(DesignMetrics.bodyStackSpacing(.compact), 2)
        XCTAssertEqual(DesignMetrics.bodyStackSpacing(.comfortable), 4)
        XCTAssertEqual(DesignMetrics.mediaMaxWidth(.compact), 320)
        XCTAssertEqual(DesignMetrics.mediaMaxWidth(.comfortable), 440)
    }

    /// The desktop design's reference layout (1264 × 944 window).
    func testDesktopReferenceLayout() {
        XCTAssertEqual(DesignMetrics.desktopSidebarWidth, 236)
        XCTAssertEqual(DesignMetrics.desktopTimelineWidth, 600)
        XCTAssertEqual(DesignMetrics.desktopDetailWidth, 428)
        XCTAssertEqual(DesignMetrics.desktopAccountBarHeight, 78)
        XCTAssertEqual(DesignMetrics.desktopPostHorizontalPadding, 24)
        XCTAssertEqual(DesignMetrics.desktopAvatarSize, 42)
        XCTAssertEqual(DesignMetrics.desktopAvatarGap, 14)
        XCTAssertEqual(DesignMetrics.desktopMediaCornerRadius, 12)
        XCTAssertEqual(DesignMetrics.desktopSceneryHeight, 204)
    }

    func testMinimumTouchTargetIs44() {
        XCTAssertEqual(DesignMetrics.minimumTouchTarget, 44)
    }
}
