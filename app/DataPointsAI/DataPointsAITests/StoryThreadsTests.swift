import XCTest
@testable import DataPointsAI

@MainActor
final class StoryThreadsTests: XCTestCase {
    private let threads = StoryThreads(stories: [[1, 2, 3], [4, 5], [6]])

    private func arrange(_ ids: [Int], expanded: Set<Int> = []) -> (items: [Int], roles: [Int: StoryRole]) {
        threads.arrange(ids, id: { $0 }, expanded: expanded)
    }

    func testCollapsedStoryShowsOnlyItsLeadWithACount() {
        let result = arrange([9, 2, 4, 1, 3, 5])
        XCTAssertEqual(result.items, [9, 2, 4])
        XCTAssertEqual(result.roles, [
            2: .lead(story: 0, count: 3, isExpanded: false),
            4: .lead(story: 1, count: 2, isExpanded: false),
        ])
    }

    func testExpandedStoryListsItsMembersUnderTheLead() {
        let result = arrange([9, 2, 4, 1, 3, 5], expanded: [0])
        XCTAssertEqual(result.items, [9, 2, 1, 3, 4])
        XCTAssertEqual(result.roles[2], .lead(story: 0, count: 3, isExpanded: true))
        XCTAssertEqual(result.roles[1], .member(story: 0))
        XCTAssertEqual(result.roles[3], .member(story: 0))
        XCTAssertNil(result.roles[9])
    }

    func testAStoryWithOneArticleInTheSectionIsAnOrdinaryRow() {
        let result = arrange([1, 4, 9])
        XCTAssertEqual(result.items, [1, 4, 9])
        XCTAssertTrue(result.roles.isEmpty)
    }

    func testSingleArticleStoriesAndSecondStoriesAreIgnored() {
        let overlapping = StoryThreads(stories: [[6], [1, 2], [2, 3]])
        XCTAssertEqual(overlapping.storyOf, [1: 1, 2: 1, 3: 2])
        XCTAssertTrue(StoryThreads(stories: [[7], [8, 8]]).isEmpty)
    }

    func testNoStoriesLeavesTheListAlone() {
        let result = StoryThreads().arrange([3, 1, 2], id: { $0 }, expanded: [])
        XCTAssertEqual(result.items, [3, 1, 2])
        XCTAssertTrue(result.roles.isEmpty)
    }
}

@MainActor
final class StoryWindowTests: XCTestCase {
    func testAWeekInTwoDayWindowsNewestFirst() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let windows = StoryThreads.windows(endingAt: now)
        XCTAssertEqual(windows.count, 4)
        XCTAssertEqual(windows[0].until, now)
        XCTAssertEqual(windows[0].since, now.addingTimeInterval(-2 * 86_400))
        XCTAssertEqual(windows[1].until, windows[0].since)
        XCTAssertEqual(windows[3].since, now.addingTimeInterval(-8 * 86_400))
    }
}
