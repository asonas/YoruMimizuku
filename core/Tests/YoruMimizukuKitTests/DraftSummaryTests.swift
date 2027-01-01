import XCTest
@testable import YoruMimizukuKit

final class DraftSummaryTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    func testPreviewAndMinuteBoundary() {
        let date = Date(timeIntervalSince1970: 1_798_761_600)
        let summary = DraftSummary(id: UUID(), savedAt: date, kind: .reply(handle: "alice"),
                                   text: " \nhello\r\n\nworld \n", imageCount: 1, hasVideo: false, thumbnailURL: nil)
        XCTAssertEqual(summary.preview, "hello world")
        XCTAssertEqual(summary.kindLabel, "@alice への返信")
        XCTAssertEqual(summary.detail(now: date.addingTimeInterval(59)), "たった今 ・ 画像 1枚")
        XCTAssertEqual(summary.detail(now: date.addingTimeInterval(60)), "1分前 ・ 画像 1枚")
    }

    func testKindsAndBlankPreview() {
        for (kind, label) in [(DraftSummary.Kind.post, "新規投稿"), (.reply(handle: "h"), "@h への返信"),
                              (.quote(handle: "h"), "@h の投稿を引用")] {
            let summary = DraftSummary(id: UUID(), savedAt: date(2027, 1, 1), kind: kind,
                                       text: " \n\r\t", imageCount: 0, hasVideo: false, thumbnailURL: nil)
            XCTAssertEqual(summary.kindLabel, label)
            XCTAssertNil(summary.preview)
        }
    }

    func testTimeBoundariesInTokyo() {
        let now = date(2027, 1, 2, 2)
        let cases: [(Date, String)] = [
            (now.addingTimeInterval(1), "たった今"), (now.addingTimeInterval(-59), "たった今"),
            (now.addingTimeInterval(-60), "1分前"), (now.addingTimeInterval(-59 * 60), "59分前"),
            (now.addingTimeInterval(-3600), "1時間前"), (date(2027, 1, 1, 21, 40), "昨日 21:40"),
            (date(2027, 1, 1, 0, 5), "昨日 0:05"), (date(2026, 12, 29), "2026年12月29日")
        ]
        for (saved, expected) in cases {
            let summary = DraftSummary(id: UUID(), savedAt: saved, kind: .post, text: "",
                                       imageCount: 0, hasVideo: false, thumbnailURL: nil)
            XCTAssertEqual(summary.detail(now: now, calendar: calendar), expected)
        }
        let summary = DraftSummary(id: UUID(), savedAt: date(2026, 12, 29), kind: .post, text: "",
                                   imageCount: 0, hasVideo: true, thumbnailURL: nil)
        XCTAssertEqual(summary.detail(now: date(2026, 12, 31), calendar: calendar), "12月29日 ・ 動画")
        XCTAssertEqual(summary.detail(now: date(2027, 1, 1), calendar: calendar), "2026年12月29日 ・ 動画")
        let midnight = DraftSummary(id: UUID(), savedAt: date(2026, 12, 31, 23, 58), kind: .post,
                                    text: "", imageCount: 0, hasVideo: false, thumbnailURL: nil)
        XCTAssertEqual(midnight.detail(now: date(2027, 1, 1), calendar: calendar), "2分前")
    }
}
