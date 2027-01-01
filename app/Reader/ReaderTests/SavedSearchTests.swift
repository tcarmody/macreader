import Foundation
import SwiftUI
import XCTest
@testable import ReaderKit

@MainActor
final class SavedSearchTests: XCTestCase {
    /// As the backend sends it: UTC, with microseconds once a search has been used.
    private let usedJSON = #"{"id":3,"name":"apple silicon","query":"apple silicon","include_summaries":false,"last_used_at":"2026-12-30T09:15:00.123456Z","created_at":"2026-12-01T08:00:00Z"}"#
    private let newJSON = #"{"id":4,"name":"rail","query":"rail","include_summaries":true,"last_used_at":null,"created_at":"2026-12-31T08:00:00Z"}"#

    private func makeClient() -> APIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ScriptedURLProtocol.self]
        return APIClient(
            baseURL: URL(string: "https://backend.test")!,
            apiKey: nil,
            session: URLSession(configuration: config),
            retryDelays: [],
            reconnect: BackendReconnectState()
        )
    }

    // MARK: - API calls

    func testListKeepsTheServersOrderAndDecodesEveryField() async throws {
        ScriptedURLProtocol.script([.status(200, "[\(usedJSON),\(newJSON)]")])

        let searches = try await makeClient().getSavedSearches()

        XCTAssertEqual(ScriptedURLProtocol.requests, ["GET /searches/saved"])
        XCTAssertEqual(searches.map(\.id), [3, 4])
        XCTAssertEqual(searches[0].query, "apple silicon")
        XCTAssertFalse(searches[0].includeSummaries)
        XCTAssertNotNil(searches[0].lastUsedAt)
        XCTAssertNil(searches[1].lastUsedAt)
    }

    func testCreateSendsTheFieldsTheBackendExpects() async throws {
        ScriptedURLProtocol.script([.status(201, newJSON)])

        let saved = try await makeClient().createSavedSearch(name: "rail", query: "rail", includeSummaries: true)

        XCTAssertEqual(saved.id, 4)
        XCTAssertEqual(ScriptedURLProtocol.requests, ["POST /searches/saved"])
        let body = try XCTUnwrap(ScriptedURLProtocol.bodies.first)
        let sent = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(Set(sent.keys), ["name", "query", "include_summaries"])
        XCTAssertEqual(sent["name"] as? String, "rail")
        XCTAssertEqual(sent["query"] as? String, "rail")
        XCTAssertEqual(sent["include_summaries"] as? Bool, true)
    }

    /// The backend answers 204 with no body. That used to fail to decode, so a
    /// search deleted on the server stayed in the sidebar behind an error.
    func testDeleteAcceptsAnEmptyReply() async throws {
        ScriptedURLProtocol.script([.status(204, "")])
        try await makeClient().deleteSavedSearch(id: 3)
        XCTAssertEqual(ScriptedURLProtocol.requests, ["DELETE /searches/saved/3"])
    }

    func testRecordingUseAcceptsAnEmptyReply() async throws {
        ScriptedURLProtocol.script([.status(204, "")])
        try await makeClient().touchSavedSearch(id: 3)
        XCTAssertEqual(ScriptedURLProtocol.requests, ["POST /searches/saved/3/use"])
    }

    func testDeletingAMissingSearchReportsA404() async {
        ScriptedURLProtocol.script([.status(404, #"{"detail":"Saved search not found"}"#)])
        do {
            try await makeClient().deleteSavedSearch(id: 3)
            XCTFail("expected the 404 to be thrown")
        } catch APIError.serverError(let code, _) {
            XCTAssertEqual(code, 404)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    func testAnEmptyReplyIsStillAnErrorWhereDataIsExpected() async {
        ScriptedURLProtocol.script([.status(200, "")])
        do {
            _ = try await makeClient().getSavedSearches()
            XCTFail("expected a decoding error")
        } catch {}
    }

    // MARK: - Models

    func testMatchingIgnoresOuterSpacesButNotTheSummariesSetting() throws {
        let saved = try JSONHelper.decode(SavedSearch.self, from: Data(newJSON.utf8))
        XCTAssertTrue(saved.matches(query: " rail ", includeSummaries: true))
        XCTAssertFalse(saved.matches(query: "rail", includeSummaries: false))
        XCTAssertFalse(saved.matches(query: "railway", includeSummaries: true))
    }

    func testFilterSurvivesARelaunch() throws {
        let saved = try JSONHelper.decode(SavedSearch.self, from: Data(newJSON.utf8))
        let stored = try JSONEncoder().encode(saved.filter)
        XCTAssertEqual(try JSONDecoder().decode(ArticleFilter.self, from: stored), .savedSearch(4, "rail"))
    }

    func testLeavingAPinnedSearchClearsOnlyItsOwnText() {
        let pinned = ArticleFilter.savedSearch(4, "rail")
        XCTAssertTrue(pinned.leavesSearchText("rail", movingTo: .unread))
        XCTAssertFalse(pinned.leavesSearchText("rail strikes", movingTo: .unread), "the user typed this")
        XCTAssertFalse(pinned.leavesSearchText("rail", movingTo: .savedSearch(3, "apple silicon")))
        XCTAssertFalse(ArticleFilter.all.leavesSearchText("rail", movingTo: .feed(1)),
                       "a typed search can be narrowed to a feed picked afterwards")
    }

    func testPinSearchChordIsNotAReaderChord() {
        XCTAssertFalse(ReaderAction.all.compactMap(\.shortcut).contains(.pinSearch))
    }
}
