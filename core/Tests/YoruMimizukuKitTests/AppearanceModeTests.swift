import XCTest
@testable import YoruMimizukuKit

final class AppearanceModeTests: XCTestCase {
    func testTheDefaultFollowsTheSystem() {
        XCTAssertEqual(AppearanceMode.default, .system)
    }

    /// The raw values are persisted, so they must not change.
    func testRawValuesAreStable() {
        XCTAssertEqual(AppearanceMode.allCases.map(\.rawValue), ["system", "light", "dark"])
    }

    func testAStoredValueFallsBackToTheSystemWhenUnknown() {
        XCTAssertEqual(AppearanceMode(stored: "dark"), .dark)
        XCTAssertEqual(AppearanceMode(stored: "sepia"), .system)
        XCTAssertEqual(AppearanceMode(stored: nil), .system)
    }
}
