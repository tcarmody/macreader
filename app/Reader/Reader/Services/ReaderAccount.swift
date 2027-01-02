import Foundation
import CryptoKit

// Who the app is signed in as, and what that account may do.
//
// There are two ways in. The curator's apps hold the backend's shared API key,
// which is always an admin. A reader signs in with Google or GitHub and holds
// a session token. The backend decides the rest: `/auth/status` says whether
// the account is an admin and which paid features it may start.

/// What the app sends to prove who it is.
enum BackendCredential: Equatable, Sendable {
    /// The shared `AUTH_API_KEY`. Always an admin.
    case apiKey(String)
    /// A session token from Google or GitHub sign-in.
    case sessionToken(String)

    /// The credential in the Keychain. The API key wins when both are there,
    /// so adding the key in Settings turns a reader's app into the curator's.
    static func stored(in keychain: KeychainService = .shared) -> BackendCredential? {
        if let key = keychain.backendAPIKey(), !key.isEmpty { return .apiKey(key) }
        if let token = keychain.sessionToken(), !token.isEmpty { return .sessionToken(token) }
        return nil
    }

    var headers: [String: String] {
        switch self {
        case .apiKey(let key): return ["X-API-Key": key]
        case .sessionToken(let token): return ["Authorization": "Bearer \(token)"]
        }
    }
}

/// A feature that costs money each time it is used. The backend grants these
/// one by one (`auth.capabilities_for`), so the app asks for them by name and
/// never infers them from the role.
enum Capability: String, CaseIterable, Sendable {
    case ask
    case related
    case summarize
}

/// What the app knows about the signed-in account.
struct AccountStatus: Equatable, Sendable {
    /// The reader's address. Nil for the shared API key.
    var email: String?
    var isAdmin: Bool
    var capabilities: Set<Capability>

    /// What to assume before the backend has answered, or with no network:
    /// the API key is the curator's, and a session token is a reader's.
    static func assumed(for credential: BackendCredential?) -> AccountStatus {
        switch credential {
        case .apiKey:
            return AccountStatus(email: nil, isAdmin: true, capabilities: Set(Capability.allCases))
        case .sessionToken, .none:
            return AccountStatus(email: nil, isAdmin: false, capabilities: [])
        }
    }

    /// Whether the app should behave as a reader's: the account isn't an
    /// admin, or an admin has turned on View as Reader.
    func isReaderMode(viewingAsReader: Bool) -> Bool {
        !isAdmin || viewingAsReader
    }

    /// Whether this account may start a paid feature. Off while viewing as a
    /// reader, so the preview shows what a reader would be offered.
    func can(_ capability: Capability, viewingAsReader: Bool) -> Bool {
        !viewingAsReader && capabilities.contains(capability)
    }

    init(email: String?, isAdmin: Bool, capabilities: Set<Capability>) {
        self.email = email
        self.isAdmin = isAdmin
        self.capabilities = capabilities
    }

    init(_ status: AuthStatus) {
        email = status.user?.email
        isAdmin = status.isAdmin
        if let granted = status.capabilities {
            capabilities = Set(Capability.allCases.filter { granted[$0.rawValue] == true })
        } else {
            // A backend from before capabilities: admins had all three.
            capabilities = status.isAdmin ? Set(Capability.allCases) : []
        }
    }
}

// MARK: - Backend replies

struct AccountUser: Codable, Equatable, Sendable {
    let email: String
    let name: String?
    let provider: String
}

/// `GET /auth/status`
struct AuthStatus: Codable, Sendable {
    let user: AccountUser?
    let isAdmin: Bool
    let capabilities: [String: Bool]?

    enum CodingKeys: String, CodingKey {
        case user, capabilities
        case isAdmin = "is_admin"
    }
}

/// `POST /auth/token` and `POST /auth/refresh`
struct SessionTokenResponse: Codable, Sendable {
    let token: String
    let expiresIn: Int
    let user: AccountUser
    let isAdmin: Bool

    enum CodingKeys: String, CodingKey {
        case token, user
        case expiresIn = "expires_in"
        case isAdmin = "is_admin"
    }
}

struct LoginCodeExchange: Encodable, Sendable {
    let code: String
    let codeVerifier: String

    enum CodingKeys: String, CodingKey {
        case code
        case codeVerifier = "code_verifier"
    }
}

// MARK: - Sign-in

enum SignInProvider: String, CaseIterable, Identifiable, Sendable {
    case google
    case github

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .google: return "Google"
        case .github: return "GitHub"
        }
    }
}

enum SignInError: LocalizedError, Equatable {
    case cancelled
    case notInvited
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .cancelled:
            return "Sign-in was cancelled."
        case .notInvited:
            return "That account hasn't been invited to Reader yet."
        case .failed(let reason):
            return "Sign-in didn't finish. \(reason)"
        }
    }
}

/// The parts of app sign-in that need no browser, so they can be tested.
///
/// The app opens the backend's login page in the system's sign-in sheet with
/// a challenge, and the backend sends the sheet back to `reader://auth` with a
/// one-time code. The code is worthless without the verifier behind the
/// challenge, which never leaves the app (`backend/oauth.py`).
enum AppSignIn {
    /// The URL scheme the backend returns to. Matches `NATIVE_REDIRECTS`.
    static let callbackScheme = "reader"
    /// This app's name in the backend's `NATIVE_REDIRECTS` table.
    static let clientName = "apple"

    /// A fresh random verifier: 32 bytes, base64url, 43 characters.
    static func makeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        for index in bytes.indices { bytes[index] = UInt8.random(in: .min ... .max) }
        return base64URL(Data(bytes))
    }

    /// The S256 challenge the backend checks the verifier against.
    static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    static func loginURL(baseURL: URL, provider: SignInProvider, challenge: String) -> URL {
        var components = URLComponents(
            url: baseURL.appendingPathComponent("/auth/login/\(provider.rawValue)"),
            resolvingAgainstBaseURL: true
        )!
        components.queryItems = [
            URLQueryItem(name: "client", value: clientName),
            URLQueryItem(name: "code_challenge", value: challenge),
        ]
        return components.url!
    }

    /// The one-time code in the URL the sign-in sheet came back with.
    static func code(fromCallback url: URL) throws -> String {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let error = items.first(where: { $0.name == "error" })?.value {
            throw error == "not_invited" ? SignInError.notInvited : SignInError.failed(error)
        }
        guard url.scheme == callbackScheme,
              let code = items.first(where: { $0.name == "code" })?.value,
              !code.isEmpty else {
            throw SignInError.failed("The backend sent no sign-in code.")
        }
        return code
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
