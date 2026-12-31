// Gaps belong to the sequence, not a post ID: reposting or removing a post
// must not move the gap with it.
struct FeedRows: Equatable {
    struct Gap: Equatable {
        let id: Int
        var cursor: String
    }

    private enum Row: Equatable {
        case post(PostDisplay)
        case gap(Gap)
    }

    private var rows: [Row]
    private var nextGapID = 0
    private var gapsByPost: [String: Gap] = [:]
    private var gapsByID: [Int: Gap] = [:]

    // Preserve supplied overlaps to keep the non-holding iPad load behavior unchanged.
    init(_ posts: [PostDisplay] = []) { rows = posts.map(Row.post) }

    var posts: [PostDisplay] {
        rows.compactMap { if case let .post(post) = $0 { return post }; return nil }
    }

    // A gap with no post above it is attached to the first post below it.
    func gap(after id: String) -> Gap? { gapsByPost[id] }
    func gap(id: Int) -> Gap? { gapsByID[id] }

    // An ID alone cannot prove continuity: a repost can bring an old post to the head.
    static func sameAppearance(_ lhs: PostDisplay, _ rhs: PostDisplay) -> Bool {
        lhs.id == rhs.id && (lhs.repostKey ?? lhs.contextLabel) == (rhs.repostKey ?? rhs.contextLabel)
    }

    mutating func compactMap(_ transform: (PostDisplay) -> PostDisplay?) {
        rows = rows.compactMap { row in
            guard case let .post(post) = row else { return row }
            return transform(post).map(Row.post)
        }
        indexGaps()
    }

    @discardableResult
    mutating func remove(_ id: String) -> (post: PostDisplay, index: Int)? {
        guard let index = rows.firstIndex(where: { if case let .post(post) = $0 { return post.id == id }; return false }),
              case let .post(post) = rows[index] else { return nil }
        rows.removeAll { if case let .post(post) = $0 { return post.id == id }; return false }
        indexGaps()
        return (post, index)
    }

    mutating func insert(_ removed: (post: PostDisplay, index: Int)) {
        guard !posts.contains(where: { $0.id == removed.post.id }) else { return }
        rows.insert(.post(removed.post), at: min(removed.index, rows.count))
        indexGaps()
    }

    mutating func append(_ older: [PostDisplay]) {
        var seen = Set<String>()
        rows = rows.filter { if case let .post(post) = $0 { return seen.insert(post.id).inserted }; return true }
        for post in older where seen.insert(post.id).inserted { rows.append(.post(post)) }
        indexGaps()
    }

    mutating func merge(head fresh: [PostDisplay], page: [PostDisplay], cursor: String?) {
        let pageByID = Dictionary(grouping: page, by: \.id)
        let deepest = rows.lastIndex { row in
            if case let .post(post) = row { return pageByID[post.id]?.contains { Self.sameAppearance(post, $0) } == true }
            return false
        }
        var seen = Set<String>()
        var head = fresh.filter { seen.insert($0.id).inserted }.map(Row.post)
        if deepest == nil, let cursor, !page.isEmpty {
            head.append(.gap(Gap(id: nextGapID, cursor: cursor)))
            nextGapID += 1
        }
        // The head page is contiguous through the match, so gaps above it are filled.
        // Lower gaps keep their cursors; filling them later discards any overlap.
        rows = head + rows.enumerated().compactMap { index, row in
            switch row {
            case let .post(post): return seen.insert(post.id).inserted ? row : nil
            case .gap: return deepest.map { index < $0 } == true ? nil : row
            }
        }
        indexGaps()
    }

    mutating func fill(_ gapID: Int, with additions: [PostDisplay], page: [PostDisplay], cursor: String?) {
        guard let gap = gap(id: gapID),
              let start = rows.firstIndex(of: .gap(gap)) else { return }
        // The head page may already reach partway into this gap; matches above
        // the gap therefore do not establish continuity below it.
        let below = Dictionary(grouping: rows.enumerated().dropFirst(start + 1).compactMap { index, row -> (index: Int, post: PostDisplay)? in
            if case let .post(post) = row { return (index, post) }; return nil
        }, by: { $0.post.id })
        let visible = Dictionary(additions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set(posts.map(\.id))
        var insertion = start
        var deepest: Int?
        // Keep positions in the original rows until rebuilding, so insertions
        // cannot invalidate the indexed matches or shift later insertion points.
        var inserted: [Int: [Row]] = [:]
        for post in page {
            if let match = below[post.id]?.last(where: { Self.sameAppearance($0.post, post) })?.index {
                insertion = max(insertion, match + 1)
                deepest = max(deepest ?? match, match)
            }
            // Do not move an existing ID: its row may be the one being read.
            if let addition = visible[post.id], seen.insert(post.id).inserted {
                inserted[insertion, default: []].append(.post(addition))
            }
        }
        var result: [Row] = []
        for index in 0...rows.count {
            if let additions = inserted[index] { result.append(contentsOf: additions) }
            if deepest == nil, index == insertion, let cursor, cursor != gap.cursor {
                result.append(.gap(Gap(id: gapID, cursor: cursor)))
            }
            guard index < rows.count else { continue }
            let row = rows[index]
            if case let .gap(value) = row {
                if let deepest, index >= start, index <= deepest { continue }
                if deepest == nil, value.id == gapID { continue }
            }
            result.append(row)
        }
        rows = result
        indexGaps()
    }

    private mutating func indexGaps() {
        gapsByPost.removeAll(keepingCapacity: true)
        gapsByID.removeAll(keepingCapacity: true)
        var previous: String?
        var leading: [Gap] = []
        for row in rows {
            switch row {
            case let .post(post):
                if previous == nil, let first = leading.first { gapsByPost[post.id] = first }
                previous = post.id
            case let .gap(gap):
                gapsByID[gap.id] = gap
                if let previous {
                    if gapsByPost[previous] == nil { gapsByPost[previous] = gap }
                } else { leading.append(gap) }
            }
        }
    }
}
