import Foundation

/// How an article row takes part in a story thread.
enum StoryRole: Equatable, Sendable {
    /// The first article of a story in its section: the row that stands for
    /// the thread, with how many articles it holds there.
    case lead(story: Int, count: Int, isExpanded: Bool)
    /// Another article of an expanded story, shown under its lead.
    case member(story: Int)
}

/// Same-event articles shown as one thread in the article list, the way Mail
/// shows a conversation (BLUESKY.md, "Story groups as threads"). The lead row
/// is a real article with its own headline; the generated story label is not
/// shown. Off unless View > Group by Story is on.
struct StoryThreads: Equatable, Sendable {
    /// Article id to story id.
    private(set) var storyOf: [Int: Int] = [:]

    init() {}

    /// `stories` are lists of article ids, one list per story. Stories with
    /// fewer than two articles, and an article's second story, are ignored.
    init(stories: [[Int]]) {
        for (story, members) in stories.enumerated() where Set(members).count > 1 {
            for article in members where storyOf[article] == nil {
                storyOf[article] = story
            }
        }
    }

    var isEmpty: Bool { storyOf.isEmpty }

    /// The windows the list asks the backend for: the last `days`, newest
    /// first, in two-day pieces. One detection pass only reads so much text,
    /// so a week in one window would leave most of it unread.
    static func windows(endingAt now: Date, days: Int = 8, step: Int = 2) -> [(since: Date, until: Date)] {
        stride(from: 0, to: days, by: step).map { start in
            let until = now.addingTimeInterval(-Double(start) * 86_400)
            return (until.addingTimeInterval(-Double(step) * 86_400), until)
        }
    }

    /// Arranges one section of the list. The first article of each story, in
    /// the order given, leads it. A collapsed story hides its other articles;
    /// an expanded one lists them straight after the lead. A story with only
    /// one article in the section is left as an ordinary row.
    func arrange<Item>(
        _ items: [Item], id: (Item) -> Int, expanded: Set<Int>
    ) -> (items: [Item], roles: [Int: StoryRole]) {
        var members: [Int: [Item]] = [:]
        for item in items {
            if let story = storyOf[id(item)] { members[story, default: []].append(item) }
        }
        var arranged: [Item] = []
        var roles: [Int: StoryRole] = [:]
        var placed: Set<Int> = []
        for item in items {
            guard let story = storyOf[id(item)], let thread = members[story], thread.count > 1 else {
                arranged.append(item)
                continue
            }
            guard placed.insert(story).inserted else { continue }
            let isExpanded = expanded.contains(story)
            arranged.append(item)
            roles[id(item)] = .lead(story: story, count: thread.count, isExpanded: isExpanded)
            if isExpanded {
                for member in thread.dropFirst() {
                    arranged.append(member)
                    roles[id(member)] = .member(story: story)
                }
            }
        }
        return (arranged, roles)
    }
}
