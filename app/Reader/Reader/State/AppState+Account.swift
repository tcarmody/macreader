import Foundation

// MARK: - Account: sign-in, role and paid features
extension AppState {

    var isReaderMode: Bool { account.isReaderMode(viewingAsReader: viewAsReader) }

    func can(_ capability: Capability) -> Bool {
        account.can(capability, viewingAsReader: viewAsReader)
    }

    /// Signs a reader in with Google or GitHub through the system's sign-in
    /// sheet, and keeps the session token in the Keychain.
    func signIn(with provider: SignInProvider) async throws {
        let verifier = AppSignIn.makeVerifier()
        let loginURL = AppSignIn.loginURL(
            baseURL: APIClient.defaultBaseURL,
            provider: provider,
            challenge: AppSignIn.challenge(for: verifier)
        )
        let callback = try await webSignIn.start(url: loginURL, callbackScheme: AppSignIn.callbackScheme)
        let code = try AppSignIn.code(fromCallback: callback)

        let reply = try await APIClient(credential: nil).exchangeLoginCode(code, verifier: verifier)
        try KeychainService.shared.saveSessionToken(reply.token)
        sessionExpired = false
        apiClient = APIClient()
        account = AccountStatus(email: reply.user.email, isAdmin: reply.isAdmin, capabilities: [])
        await loadAccount()
    }

    /// Asks the backend who this app is. Keeps what it had when the backend
    /// can't be reached.
    func loadAccount() async {
        guard let status = try? await apiClient.getAuthStatus() else { return }
        account = AccountStatus(status)
    }

    /// A session token lasts a week, so each launch trades it for a fresh one.
    /// If the backend no longer accepts it (expired, or the address left the
    /// invite list), the token is dropped and the app asks to sign in again.
    func renewSession() async {
        guard case .sessionToken = apiClient.credential else { return }
        do {
            let reply = try await apiClient.refreshSession()
            try KeychainService.shared.saveSessionToken(reply.token)
            apiClient = APIClient()
        } catch APIError.serverError(let code, _) where code == 401 || code == 403 {
            try? KeychainService.shared.deleteSessionToken()
            apiClient = APIClient()
            account = .assumed(for: apiClient.credential)
            sessionExpired = true
        } catch {
            // No network, or the backend is restarting: keep the token.
        }
    }

    /// Turns View as Reader on or off and reloads, since the backend returns
    /// different feeds and stories for a reader.
    func setViewAsReader(_ isOn: Bool) async {
        guard isOn != viewAsReader else { return }
        UserDefaults.standard.set(isOn, forKey: APIClient.viewAsReaderKey)
        viewAsReader = isOn
        await restartServer()
    }

    /// Forgets the reader's session. The curator's API key, if any, stays.
    func signOutReader() {
        try? KeychainService.shared.deleteSessionToken()
        apiClient = APIClient()
        account = .assumed(for: apiClient.credential)
    }
}
