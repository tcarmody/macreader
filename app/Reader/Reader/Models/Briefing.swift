import Foundation

/// The line above the article list: the day, how much is unread and from
/// how many sources, and what it is mostly about.
struct Briefing: Equatable {
    /// "Friday, January 1"
    let day: String
    /// "42 unread from 12 sources", or "You're caught up".
    let count: String
    /// "Mostly AI chips, regulation and open models", or nil with no topics.
    let topics: String?

    init(feeds: [Feed], topics: [TopicInfo], now: Date = Date(), locale: Locale = .current) {
        let unread = feeds.reduce(0) { $0 + $1.unreadCount }
        let sources = feeds.filter { $0.unreadCount > 0 }.count
        day = now.formatted(.dateTime.weekday(.wide).month(.wide).day().locale(locale))
        count = unread == 0
            ? "You\u{2019}re caught up"
            : "\(unread.formatted(.number.locale(locale))) unread from \(sources) \(sources == 1 ? "source" : "sources")"
        let names = topics.sorted { $0.count > $1.count }.prefix(3).map(\.label)
        self.topics = names.isEmpty ? nil : "Mostly " + Briefing.list(names)
    }

    /// "a", "a and b", "a, b and c".
    private static func list(_ names: [String]) -> String {
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }

    /// One sentence for VoiceOver.
    var spoken: String {
        [day, count, topics].compactMap { $0 }.joined(separator: ". ")
    }
}
