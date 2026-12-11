import XCTest
@testable import YoruMimizukuKit

final class HLSVariantTests: XCTestCase {
    private let master = URL(string: "https://video.bsky.app/watch/did/cid/playlist.m3u8")!

    /// The shape video.bsky.app serves: the lowest rendition first.
    private let playlist = """
    #EXTM3U
    #EXT-X-VERSION:3
    #EXT-X-STREAM-INF:PROGRAM-ID=0,BANDWIDTH=1097920,AVERAGE-BANDWIDTH=857586,CODECS="avc1.4d401e",RESOLUTION=360x576
    360p/video.m3u8?session_id=abc
    #EXT-X-STREAM-INF:PROGRAM-ID=0,BANDWIDTH=4123730,AVERAGE-BANDWIDTH=3040382,CODECS="avc1.4d401f",RESOLUTION=720x1152
    720p/video.m3u8?session_id=abc
    """

    func testParsesEachRenditionWithItsWidthAndAbsoluteURL() {
        let variants = HLSVariant.parse(playlist, relativeTo: master)
        XCTAssertEqual(variants, [
            HLSVariant(width: 360, url: URL(string: "https://video.bsky.app/watch/did/cid/360p/video.m3u8?session_id=abc")!),
            HLSVariant(width: 720, url: URL(string: "https://video.bsky.app/watch/did/cid/720p/video.m3u8?session_id=abc")!)
        ])
    }

    func testPicksTheSmallestRenditionAtLeastAsWideAsTheView() {
        let variants = HLSVariant.parse(playlist, relativeTo: master)
        XCTAssertEqual(HLSVariant.best(in: variants, forPixelWidth: 300)?.width, 360)
        XCTAssertEqual(HLSVariant.best(in: variants, forPixelWidth: 500)?.width, 720)
    }

    func testPicksTheWidestWhenNoneIsWideEnough() {
        let variants = HLSVariant.parse(playlist, relativeTo: master)
        XCTAssertEqual(HLSVariant.best(in: variants, forPixelWidth: 1200)?.width, 720)
    }

    func testAMediaPlaylistHasNoRenditions() {
        let media = "#EXTM3U\n#EXTINF:4.0,\nvideo0.ts\n"
        XCTAssertTrue(HLSVariant.parse(media, relativeTo: master).isEmpty)
        XCTAssertNil(HLSVariant.best(in: [], forPixelWidth: 500))
    }
}
