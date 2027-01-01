import Foundation
import XCTest
@testable import ReaderKit

@MainActor
final class OfflineResponseCacheTests: XCTestCase {
    private var directory: URL!
    private var cache: OfflineResponseCache!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("offline-cache-tests-\(UUID().uuidString)", isDirectory: true)
        cache = OfflineResponseCache(directory: directory)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeClient(cache: OfflineResponseCache?) -> APIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ScriptedURLProtocol.self]
        return APIClient(
            baseURL: URL(string: "https://backend.test")!,
            apiKey: nil,
            session: URLSession(configuration: config),
            retryDelays: [],
            reconnect: BackendReconnectState(),
            offlineCache: cache
        )
    }

    private let savedSearches = #"[{"id":7,"name":"chips","query":"chips","include_summaries":false,"last_used_at":null,"created_at":"2026-12-01T08:00:00Z"}]"#

    func testAReplyIsServedAgainWhenTheNetworkIsGone() async throws {
        let client = makeClient(cache: cache)
        ScriptedURLProtocol.script([.status(200, savedSearches), .failure(.notConnectedToInternet)])

        let online = try await client.getSavedSearches()
        let offline = try await client.getSavedSearches()

        XCTAssertEqual(online.map(\.id), [7])
        XCTAssertEqual(offline.map(\.id), [7])
        XCTAssertEqual(ScriptedURLProtocol.requests.count, 2)
    }

    func testWithoutASavedReplyTheNetworkErrorIsThrown() async {
        let client = makeClient(cache: cache)
        ScriptedURLProtocol.script([.failure(.notConnectedToInternet)])

        do {
            _ = try await client.getSavedSearches()
            XCTFail("expected the network error")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet)
        }
    }

    func testABackendErrorIsNotAnsweredFromTheCache() async throws {
        let client = makeClient(cache: cache)
        ScriptedURLProtocol.script([.status(200, savedSearches), .status(401, "no")])

        _ = try await client.getSavedSearches()
        do {
            _ = try await client.getSavedSearches()
            XCTFail("expected the backend's error")
        } catch {
            XCTAssertNil(error as? URLError)
        }
    }

    func testAClientWithoutACacheSavesNothing() async throws {
        let client = makeClient(cache: nil)
        ScriptedURLProtocol.script([.status(200, savedSearches)])

        _ = try await client.getSavedSearches()

        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    private func article(_ id: Int) -> String {
        #"{"id":\#(id),"feed_id":2,"url":"https://example.com/\#(id)","title":"T","is_read":false,"is_bookmarked":false,"created_at":"2026-12-01T08:00:00Z"}"#
    }

    func testSavingForOfflineFetchesOnlyWhatIsMissing() async throws {
        let client = makeClient(cache: cache)
        ScriptedURLProtocol.script([.status(200, article(1)), .status(200, article(2))])
        let first = await client.saveArticlesForOffline(ids: [1, 2])
        XCTAssertEqual(first, 2)

        ScriptedURLProtocol.script([.status(200, article(3))])
        let second = await client.saveArticlesForOffline(ids: [1, 2, 3])
        XCTAssertEqual(second, 1)
        XCTAssertEqual(ScriptedURLProtocol.requests, ["GET /articles/3"])

        // The saved copy opens with no network.
        ScriptedURLProtocol.script([.failure(.notConnectedToInternet)])
        let offline = try await client.getArticle(id: 2)
        XCTAssertEqual(offline.id, 2)
    }

    func testSavingForOfflineStopsWhenTheNetworkGoes() async {
        let client = makeClient(cache: cache)
        ScriptedURLProtocol.script([.status(200, article(1)), .failure(.notConnectedToInternet), .status(200, article(3))])

        let fetched = await client.saveArticlesForOffline(ids: [1, 2, 3])

        XCTAssertEqual(fetched, 1)
        XCTAssertEqual(ScriptedURLProtocol.requests.count, 2)
    }

    func testSavingForOfflineSkipsAnArticleTheBackendRefuses() async {
        let client = makeClient(cache: cache)
        ScriptedURLProtocol.script([.status(404, "gone"), .status(200, article(2))])

        let fetched = await client.saveArticlesForOffline(ids: [1, 2])

        XCTAssertEqual(fetched, 1)
    }

    func testOfflineErrorsAreRecognized() {
        XCTAssertTrue(URLError(.notConnectedToInternet).isOffline)
        XCTAssertTrue(URLError(.timedOut).isOffline)
        XCTAssertFalse(URLError(.cancelled).isOffline)
        XCTAssertFalse(APIError.serverError(500, "x").isOffline)
    }

    func testHealthSearchAndChatAreNeverSaved() {
        XCTAssertFalse(OfflineResponseCache.isCacheable(path: "/status"))
        XCTAssertFalse(OfflineResponseCache.isCacheable(path: "/search"))
        XCTAssertFalse(OfflineResponseCache.isCacheable(path: "/digest/auto"))
        XCTAssertFalse(OfflineResponseCache.isCacheable(path: "/articles/12/chat"))
        XCTAssertTrue(OfflineResponseCache.isCacheable(path: "/articles"))
        XCTAssertTrue(OfflineResponseCache.isCacheable(path: "/articles/12"))
        XCTAssertTrue(OfflineResponseCache.isCacheable(path: "/searches/saved"))
    }

    func testTheQueryIsPartOfTheKey() {
        let all = URL(string: "https://backend.test/articles?limit=100")!
        let unread = URL(string: "https://backend.test/articles?unread_only=true&limit=100")!
        cache.store(Data("all".utf8), for: all)
        cache.store(Data("unread".utf8), for: unread)

        XCTAssertEqual(cache.data(for: all), Data("all".utf8))
        XCTAssertEqual(cache.data(for: unread), Data("unread".utf8))
    }

    func testPruneDropsOnlyOldReplies() throws {
        let url = URL(string: "https://backend.test/feeds")!
        cache.store(Data("[]".utf8), for: url)

        cache.prune(now: Date().addingTimeInterval(60))
        XCTAssertNotNil(cache.data(for: url))

        cache.prune(now: Date().addingTimeInterval(OfflineResponseCache.maxAge + 60))
        XCTAssertNil(cache.data(for: url))
    }
}
