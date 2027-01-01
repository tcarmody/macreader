import Foundation
import XCTest
@testable import ReaderKit

@MainActor
final class OfflineChangesTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("offline-changes-tests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeClient() -> APIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ScriptedURLProtocol.self]
        return APIClient(
            baseURL: URL(string: "https://backend.test")!,
            apiKey: nil,
            session: URLSession(configuration: config),
            retryDelays: [],
            reconnect: BackendReconnectState(),
            offlineCache: nil
        )
    }

    private let ok = #"{"success":true}"#
    private func bookmark(_ on: Bool) -> String { #"{"success":true,"is_bookmarked":\#(on)}"# }

    // MARK: - The queue

    func testTheLatestStateForAnArticleReplacesAnEarlierOne() {
        var changes: [Int: OfflineChange] = [:]
        changes.record(articleIds: [1, 2], isRead: true)
        changes.record(articleIds: [1], isBookmarked: true)
        changes.record(articleIds: [2], isRead: false)

        XCTAssertEqual(changes, [
            1: OfflineChange(isRead: true, isBookmarked: true),
            2: OfflineChange(isRead: false, isBookmarked: nil),
        ])
    }

    func testForgettingAStateLeavesTheOtherWaiting() {
        var changes: [Int: OfflineChange] = [1: OfflineChange(isRead: true, isBookmarked: true),
                                            2: OfflineChange(isRead: true, isBookmarked: nil)]
        changes.forget(articleIds: [1, 2], read: true)

        XCTAssertEqual(changes, [1: OfflineChange(isRead: nil, isBookmarked: true)])
    }

    func testAChangeMadeDuringASyncIsKept() {
        let sent: [Int: OfflineChange] = [1: OfflineChange(isRead: true), 2: OfflineChange(isRead: true)]
        var now = sent
        now.record(articleIds: [2], isRead: false)   // changed while the sync ran
        now.record(articleIds: [3], isBookmarked: true)

        let merged = now.merging(sent: sent, remaining: [:])

        XCTAssertEqual(merged, [2: OfflineChange(isRead: false), 3: OfflineChange(isBookmarked: true)])
    }

    func testChangesSurviveOnDisk() {
        let store = OfflineChangeStore(file: directory.appendingPathComponent("changes.json"))
        XCTAssertEqual(store.load(), [:])

        let changes = [41: OfflineChange(isRead: true, isBookmarked: false)]
        store.save(changes)
        XCTAssertEqual(store.load(), changes)

        store.save([:])
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file.path))
    }

    // MARK: - Sending

    func testWaitingChangesAreSent() async {
        let client = makeClient()
        ScriptedURLProtocol.script([.status(200, ok), .status(200, bookmark(true))])

        let remaining = await client.sendOfflineChanges([7: OfflineChange(isRead: true, isBookmarked: true)])

        XCTAssertEqual(remaining, [:])
        XCTAssertEqual(ScriptedURLProtocol.requests.count, 2)
        XCTAssertTrue(ScriptedURLProtocol.requests[0].hasPrefix("POST /articles/7/read"))
        XCTAssertTrue(ScriptedURLProtocol.requests[1].hasPrefix("POST /articles/7/bookmark"))
    }

    func testABookmarkThatLandsWrongIsToggledBack() async {
        let client = makeClient()
        // The article was already saved elsewhere, so the toggle unsaved it.
        ScriptedURLProtocol.script([.status(200, bookmark(false)), .status(200, bookmark(true))])

        let remaining = await client.sendOfflineChanges([7: OfflineChange(isBookmarked: true)])

        XCTAssertEqual(remaining, [:])
        XCTAssertEqual(ScriptedURLProtocol.requests.count, 2)
    }

    func testSendingStopsWhileThereIsStillNoNetwork() async {
        let client = makeClient()
        ScriptedURLProtocol.script([.status(200, ok), .failure(.notConnectedToInternet), .status(200, ok)])
        let changes = [1: OfflineChange(isRead: true), 2: OfflineChange(isRead: true), 3: OfflineChange(isRead: true)]

        let remaining = await client.sendOfflineChanges(changes)

        XCTAssertEqual(remaining, [2: OfflineChange(isRead: true), 3: OfflineChange(isRead: true)])
        XCTAssertEqual(ScriptedURLProtocol.requests.count, 2)
    }

    func testAChangeToAMissingArticleIsDroppedAndOtherErrorsWait() async {
        let client = makeClient()
        ScriptedURLProtocol.script([.status(404, "gone"), .status(500, "oops"), .status(200, ok)])
        let changes = [1: OfflineChange(isRead: true), 2: OfflineChange(isRead: true), 3: OfflineChange(isRead: true)]

        let remaining = await client.sendOfflineChanges(changes)

        XCTAssertEqual(remaining, [2: OfflineChange(isRead: true)])
    }
}
