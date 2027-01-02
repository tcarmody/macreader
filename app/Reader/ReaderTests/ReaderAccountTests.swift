import Foundation
import XCTest
@testable import ReaderKit

/// Sign-in for readers, and what the app takes from the backend's account reply.
@MainActor
final class ReaderAccountTests: XCTestCase {
    private let base = URL(string: "https://backend.test")!

    private func makeClient(credential: BackendCredential?) -> APIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ScriptedURLProtocol.self]
        return APIClient(
            baseURL: base,
            credential: credential,
            session: URLSession(configuration: config),
            retryDelays: [],
            reconnect: BackendReconnectState()
        )
    }

    // MARK: - The sign-in round trip

    func testChallengeMatchesThePKCEExample() {
        // The worked example in RFC 7636, appendix B. The backend computes the
        // same thing in oauth._challenge_for.
        XCTAssertEqual(
            AppSignIn.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"),
            "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
        )
    }

    func testVerifiersAreLongEnoughAndDiffer() {
        let first = AppSignIn.makeVerifier()
        let second = AppSignIn.makeVerifier()
        XCTAssertEqual(first.count, 43, "the backend wants a challenge of 43 to 128 characters")
        XCTAssertEqual(AppSignIn.challenge(for: first).count, 43)
        XCTAssertNotEqual(first, second)
        XCTAssertNil(first.rangeOfCharacter(from: CharacterSet(charactersIn: "+/=")))
    }

    func testLoginURLNamesTheAppAndCarriesTheChallenge() {
        let url = AppSignIn.loginURL(baseURL: base, provider: .github, challenge: "abc")
        XCTAssertEqual(url.absoluteString, "https://backend.test/auth/login/github?client=apple&code_challenge=abc")
    }

    func testCallbackGivesTheCode() throws {
        let code = try AppSignIn.code(fromCallback: URL(string: "reader://auth?code=one.time-code")!)
        XCTAssertEqual(code, "one.time-code")
    }

    func testCallbackForAnUninvitedAddress() {
        XCTAssertThrowsError(
            try AppSignIn.code(fromCallback: URL(string: "reader://auth?error=not_invited")!)
        ) { error in
            XCTAssertEqual(error as? SignInError, .notInvited)
        }
    }

    func testCallbackWithNoCodeFails() {
        XCTAssertThrowsError(try AppSignIn.code(fromCallback: URL(string: "reader://auth")!))
        XCTAssertThrowsError(try AppSignIn.code(fromCallback: URL(string: "https://evil.test/?code=x")!))
    }

    func testExchangeSendsTheCodeAndVerifierAndReadsTheToken() async throws {
        ScriptedURLProtocol.script([.status(200, #"{"token":"tok","expires_in":604800,"user":{"email":"r@example.com","name":"R","provider":"google","created_at":"now"},"is_admin":false}"#)])

        let reply = try await makeClient(credential: nil).exchangeLoginCode("the-code", verifier: "the-verifier")

        XCTAssertEqual(reply.token, "tok")
        XCTAssertEqual(reply.user.email, "r@example.com")
        XCTAssertFalse(reply.isAdmin)
        XCTAssertEqual(ScriptedURLProtocol.requests, ["POST /auth/token"])
        let sent = try XCTUnwrap(
            JSONSerialization.jsonObject(with: ScriptedURLProtocol.bodies[0]) as? [String: String]
        )
        XCTAssertEqual(sent, ["code": "the-code", "code_verifier": "the-verifier"])
    }

    // MARK: - Credentials

    func testEachCredentialSignsRequestsItsOwnWay() {
        XCTAssertEqual(
            APIClient.headers(credential: .apiKey("k"), readerPreview: false),
            ["X-API-Key": "k"]
        )
        XCTAssertEqual(
            APIClient.headers(credential: .sessionToken("t"), readerPreview: false),
            ["Authorization": "Bearer t"]
        )
        XCTAssertEqual(APIClient.headers(credential: nil, readerPreview: false), [:])
    }

    func testViewAsReaderAddsThePreviewHeader() {
        XCTAssertEqual(
            APIClient.headers(credential: .apiKey("k"), readerPreview: true),
            ["X-API-Key": "k", "X-Reader-Preview": "1"]
        )
    }

    // MARK: - Role and paid features

    func testAReaderHasNoPaidFeatures() throws {
        let json = #"{"enabled":true,"google_enabled":true,"github_enabled":false,"user":{"email":"r@example.com","name":null,"provider":"google","created_at":"now"},"is_admin":false,"capabilities":{"ask":false,"related":false,"summarize":false}}"#
        let account = AccountStatus(try JSONHelper.decode(AuthStatus.self, from: Data(json.utf8)))

        XCTAssertEqual(account.email, "r@example.com")
        XCTAssertFalse(account.isAdmin)
        XCTAssertTrue(account.capabilities.isEmpty)
    }

    func testCapabilitiesAreTakenOneByOne() throws {
        // What a Pro subscriber is planned to get: Ask and related links only.
        let json = #"{"user":null,"is_admin":false,"capabilities":{"ask":true,"related":true,"summarize":false}}"#
        let account = AccountStatus(try JSONHelper.decode(AuthStatus.self, from: Data(json.utf8)))

        XCTAssertEqual(account.capabilities, [.ask, .related])
    }

    func testAnOlderBackendWithoutCapabilitiesGoesByRole() throws {
        let json = #"{"user":null,"is_admin":true}"#
        let account = AccountStatus(try JSONHelper.decode(AuthStatus.self, from: Data(json.utf8)))

        XCTAssertTrue(account.isAdmin)
        XCTAssertEqual(account.capabilities, Set(Capability.allCases))
    }

    func testBeforeTheBackendAnswersTheKeyIsTheCuratorAndATokenIsAReader() {
        XCTAssertTrue(AccountStatus.assumed(for: .apiKey("k")).isAdmin)
        XCTAssertEqual(AccountStatus.assumed(for: .apiKey("k")).capabilities, Set(Capability.allCases))
        XCTAssertFalse(AccountStatus.assumed(for: .sessionToken("t")).isAdmin)
        XCTAssertTrue(AccountStatus.assumed(for: .sessionToken("t")).capabilities.isEmpty)
        XCTAssertFalse(AccountStatus.assumed(for: nil).isAdmin)
    }

    func testViewAsReaderTurnsPaidFeaturesOffForAnAdmin() {
        let admin = AccountStatus.assumed(for: .apiKey("k"))

        XCTAssertFalse(admin.isReaderMode(viewingAsReader: false))
        XCTAssertTrue(admin.can(.ask, viewingAsReader: false))

        XCTAssertTrue(admin.isReaderMode(viewingAsReader: true))
        XCTAssertFalse(admin.can(.ask, viewingAsReader: true))

        let reader = AccountStatus.assumed(for: .sessionToken("t"))
        XCTAssertTrue(reader.isReaderMode(viewingAsReader: false))
    }

    func testStatusIsAskedWithTheSessionToken() async throws {
        ScriptedURLProtocol.script([.status(200, #"{"user":null,"is_admin":false,"capabilities":{}}"#)])

        let status = try await makeClient(credential: .sessionToken("t")).getAuthStatus()

        XCTAssertFalse(status.isAdmin)
        XCTAssertEqual(ScriptedURLProtocol.requests, ["GET /auth/status"])
    }
}
