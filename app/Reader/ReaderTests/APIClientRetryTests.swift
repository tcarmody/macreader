import Foundation
import XCTest
@testable import ReaderKit

/// Serves scripted responses, one per request, and records what was asked.
final class ScriptedURLProtocol: URLProtocol, @unchecked Sendable {
    enum Reply {
        case status(Int, String)
        case failure(URLError.Code)
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var replies: [Reply] = []
    nonisolated(unsafe) private static var seen: [String] = []
    nonisolated(unsafe) private static var sent: [Data] = []

    static func script(_ newReplies: [Reply]) {
        lock.withLock {
            replies = newReplies
            seen = []
            sent = []
        }
    }

    static var requests: [String] { lock.withLock { seen } }
    /// The body of each request, empty where there was none.
    static var bodies: [Data] { lock.withLock { sent } }

    /// URLSession hands a protocol the body as a stream, never as `httpBody`.
    private static func body(of request: URLRequest) -> Data {
        guard let stream = request.httpBodyStream else { return request.httpBody ?? Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { return data }
            data.append(contentsOf: buffer[..<count])
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let body = Self.body(of: request)
        let reply: Reply = Self.lock.withLock {
            Self.sent.append(body)
            Self.seen.append("\(request.httpMethod ?? "GET") \(request.url?.path ?? "")")
            return Self.replies.isEmpty ? .status(500, "no reply scripted") : Self.replies.removeFirst()
        }
        switch reply {
        case .status(let code, let body):
            let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        }
    }

    override func stopLoading() {}
}

@MainActor
final class APIClientRetryTests: XCTestCase {
    private var reconnect: BackendReconnectState!

    override func setUp() async throws {
        reconnect = BackendReconnectState()
    }

    private func makeClient(retryDelays: [TimeInterval] = [0.01, 0.01, 0.01]) -> APIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ScriptedURLProtocol.self]
        return APIClient(
            baseURL: URL(string: "https://backend.test")!,
            apiKey: nil,
            session: URLSession(configuration: config),
            retryDelays: retryDelays,
            reconnect: reconnect
        )
    }

    private let gateway = ScriptedURLProtocol.Reply.status(502, #"{"message":"Application failed to respond"}"#)

    func testReadRetriesThroughARedeployAndSucceeds() async throws {
        ScriptedURLProtocol.script([gateway, .failure(.cannotConnectToHost), .status(200, "[]")])

        let feeds = try await makeClient().getFeeds()

        XCTAssertEqual(feeds.count, 0)
        XCTAssertEqual(ScriptedURLProtocol.requests, ["GET /feeds", "GET /feeds", "GET /feeds"])
        XCTAssertFalse(reconnect.isReconnecting, "the banner clears once the request gets through")
    }

    func testReconnectingIsReportedWhileRetrying() async throws {
        ScriptedURLProtocol.script([gateway, .status(200, "[]")])
        let client = makeClient(retryDelays: [0.3])

        let request = Task { try await client.getFeeds() }
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(reconnect.isReconnecting)

        _ = try await request.value
        XCTAssertFalse(reconnect.isReconnecting)
    }

    func testGivesUpWithTheServerErrorWhenTheDelaysRunOut() async {
        ScriptedURLProtocol.script([gateway, gateway, gateway, gateway])

        do {
            _ = try await makeClient().getFeeds()
            XCTFail("expected the 502 to be thrown")
        } catch APIError.serverError(let code, _) {
            XCTAssertEqual(code, 502)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
        XCTAssertEqual(ScriptedURLProtocol.requests.count, 4, "one attempt, then one per delay")
        XCTAssertFalse(reconnect.isReconnecting)
    }

    func testOtherServerErrorsAreNotRetried() async {
        ScriptedURLProtocol.script([.status(500, "boom"), .status(200, "[]")])

        do {
            _ = try await makeClient().getFeeds()
            XCTFail("expected the 500 to be thrown")
        } catch APIError.serverError(let code, _) {
            XCTAssertEqual(code, 500)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
        XCTAssertEqual(ScriptedURLProtocol.requests, ["GET /feeds"])
    }

    func testActionsThatMustNotRepeatAreNotRetried() async {
        ScriptedURLProtocol.script([gateway, .status(200, #"{"is_bookmarked":true}"#)])

        do {
            _ = try await makeClient().toggleBookmark(articleId: 7)
            XCTFail("expected the 502 to be thrown")
        } catch APIError.serverError(let code, _) {
            XCTAssertEqual(code, 502)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
        XCTAssertEqual(ScriptedURLProtocol.requests, ["POST /articles/7/bookmark"])
        XCTAssertFalse(reconnect.isReconnecting)
    }

    func testMarkingReadIsRetried() async throws {
        ScriptedURLProtocol.script([gateway, .status(200, "{}")])

        try await makeClient().markRead(articleId: 7)

        XCTAssertEqual(ScriptedURLProtocol.requests, ["POST /articles/7/read", "POST /articles/7/read"])
    }

    func testHealthCheckIsNotRetried() async {
        ScriptedURLProtocol.script([gateway, .status(200, "{}")])

        do {
            _ = try await makeClient().healthCheck()
            XCTFail("expected the 502 to be thrown")
        } catch {}
        XCTAssertEqual(ScriptedURLProtocol.requests, ["GET /status"])
    }
}
