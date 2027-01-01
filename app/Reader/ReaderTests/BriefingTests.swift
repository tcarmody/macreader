import XCTest
@testable import ReaderKit

@MainActor
final class BriefingTests: XCTestCase {
    private func feed(_ id: Int, unread: Int) throws -> Feed {
        let json = """
        {"id": \(id), "url": "https://example.com/\(id).xml", "name": "Feed \(id)",
         "category": null, "unread_count": \(unread), "last_fetched": null,
         "fetch_error": null, "is_public": true}
        """
        return try JSONHelper.decode(Feed.self, from: Data(json.utf8))
    }

    private let newYearsDay = Date(timeIntervalSince1970: 1_798_819_200) // 2027-01-01 16:00 UTC
    private let us = Locale(identifier: "en_US")

    func testCountsUnreadAndTheSourcesItComesFrom() throws {
        let feeds = [try feed(1, unread: 1200), try feed(2, unread: 0), try feed(3, unread: 41)]
        let topics = [TopicInfo(label: "regulation", count: 4, articleIds: nil),
                      TopicInfo(label: "AI chips", count: 9, articleIds: nil),
                      TopicInfo(label: "open models", count: 2, articleIds: nil),
                      TopicInfo(label: "robots", count: 1, articleIds: nil)]
        let briefing = Briefing(feeds: feeds, topics: topics, now: newYearsDay, locale: us)
        XCTAssertEqual(briefing.count, "1,241 unread from 2 sources")
        XCTAssertEqual(briefing.topics, "Mostly AI chips, regulation and open models")
        XCTAssertTrue(briefing.day.contains("January 1"))
    }

    func testCaughtUpAndSingular() throws {
        XCTAssertEqual(Briefing(feeds: [try feed(1, unread: 0)], topics: [], now: newYearsDay, locale: us).count,
                       "You\u{2019}re caught up")
        let one = Briefing(feeds: [try feed(1, unread: 3)], topics: [], now: newYearsDay, locale: us)
        XCTAssertEqual(one.count, "3 unread from 1 source")
        XCTAssertNil(one.topics)
    }
}
