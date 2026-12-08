import XCTest
@testable import YoruMimizukuKit

final class HandleCaptionTests: XCTestCase {
    func testShowsTheHandleBesideADisplayName() {
        XCTAssertEqual(handleCaption(name: "Alice", handle: "alice.bsky.social"), "@alice.bsky.social")
    }

    func testOmitsTheHandleWhenTheNameFellBackToIt() {
        XCTAssertNil(handleCaption(name: "alice.bsky.social", handle: "alice.bsky.social"))
    }
}
