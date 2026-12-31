import XCTest
@testable import YoruMimizukuKit

final class FeedRowsTests: XCTestCase {
    private struct Random {
        var state: UInt64
        mutating func next(_ limit: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 32) % UInt64(limit))
        }
    }

    private struct Server {
        struct Appearance {
            let time: Int
            let post: PostDisplay
        }
        var appearances: [Appearance] = []
        var clock = 0
        var nextID = 0

        mutating func add(reposting id: String? = nil) {
            clock += 1
            let id = id ?? "post\(nextID)"
            if id == "post\(nextID)" { nextID += 1 }
            var post = PostDisplay(id: id, authorDisplayName: "Author", authorHandle: "author.test",
                                   body: id, createdAt: Date(timeIntervalSince1970: Double(clock)))
            if appearances.contains(where: { $0.post.id == id }) { post.repostKey = "did:reposter|\(clock)" }
            appearances.insert(Appearance(time: clock, post: post), at: 0)
        }

        func page(_ cursor: String?, count: Int) -> TimelinePage {
            let time = cursor.flatMap(Int.init) ?? Int.max
            let remaining = appearances.filter { $0.time < time }
            let result = Array(remaining.prefix(count))
            return TimelinePage(posts: result.map(\.post),
                                cursor: remaining.count > result.count ? result.last.map { String($0.time) } : nil)
        }
    }

    func testRandomServerHistories() {
        for seed in 0..<200 {
            var random = Random(state: UInt64(seed))
            var server = Server()
            for _ in 0..<12 { server.add() }
            let initial = server.page(nil, count: 4)
            var shown = FeedRows(initial.posts)
            var arrived: FeedRows?
            var older = initial.cursor

            func firstGap(_ rows: FeedRows) -> FeedRows.Gap? {
                rows.posts.lazy.compactMap { rows.gap(after: $0.id) }.first
            }

            for _ in 0..<24 {
                switch random.next(6) {
                case 0, 1:
                    for _ in 0...random.next(3) { server.add() }
                    if random.next(2) == 0, !server.appearances.isEmpty {
                        server.add(reposting: server.appearances[random.next(server.appearances.count)].post.id)
                    }
                    let page = server.page(nil, count: 1 + random.next(7))
                    var next = arrived ?? shown
                    next.merge(head: page.posts, page: page.posts, cursor: page.cursor)
                    arrived = next
                case 2:
                    if let next = arrived { shown = next; arrived = nil }
                case 3:
                    if let gap = firstGap(shown) {
                        let page = server.page(gap.cursor, count: 1 + random.next(7))
                        shown.fill(gap.id, with: page.posts, page: page.posts, cursor: page.cursor)
                        arrived?.fill(gap.id, with: page.posts, page: page.posts, cursor: page.cursor)
                    }
                case 4:
                    if let cursor = older {
                        let page = server.page(cursor, count: 1 + random.next(7))
                        shown.append(page.posts)
                        arrived?.append(page.posts)
                        older = page.cursor
                    }
                default:
                    if !server.appearances.isEmpty {
                        let id = server.appearances[random.next(server.appearances.count)].post.id
                        server.appearances.removeAll { $0.post.id == id }
                        shown.compactMap { $0.id == id ? nil : $0 }
                        arrived?.compactMap { $0.id == id ? nil : $0 }
                    }
                }
            }

            shown = arrived ?? shown
            let head = server.page(nil, count: 3)
            shown.merge(head: head.posts, page: head.posts, cursor: head.cursor)
            var fills = 0
            while let gap = firstGap(shown), fills < 200 {
                let page = server.page(gap.cursor, count: 1 + random.next(7))
                shown.fill(gap.id, with: page.posts, page: page.posts, cursor: page.cursor)
                fills += 1
            }
            XCTAssertNil(firstGap(shown), "seed \(seed): exceeded fill limit")
            let posts = shown.posts
            let ids = posts.map(\.id)
            XCTAssertEqual(Set(ids).count, ids.count, "seed \(seed): duplicate posts")
            let counts = Dictionary(server.appearances.map { ($0.post.id, 1) }, uniquingKeysWith: +)
            let single = Set(counts.filter { $0.value == 1 }.keys)
            let oldest = server.appearances.lastIndex { appearance in
                posts.contains { FeedRows.sameAppearance($0, appearance.post) }
            }
            let covered = oldest.map { Array(server.appearances[...$0]) } ?? []
            XCTAssertTrue(Set(covered.map { $0.post.id }).isSubset(of: Set(ids)), "seed \(seed): missing covered post")
            XCTAssertEqual(ids.filter { single.contains($0) },
                           server.appearances.map(\.post.id).filter { single.contains($0) && ids.contains($0) },
                           "seed \(seed): single-appearance order")
        }
    }
}
