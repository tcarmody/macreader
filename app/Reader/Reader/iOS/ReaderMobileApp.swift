#if os(iOS)
import SwiftUI
import DPUI

/// Reader on iPhone and iPad. Started from `ReaderiOS/main.swift`, the way
/// `RSSReaderApp` is started from `ReaderMac/main.swift`.
///
/// The iOS views live in this folder and share everything below the views
/// with the Mac app: `AppState`, `APIClient`, the models and the Keychain.
/// IOSAPP.md records what the iOS app does and leaves to the Mac.
public struct ReaderMobileApp: App {
    @StateObject private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase

    public init() {
        // EB Garamond and Courier Prime ship inside DPUI, not iOS.
        BundledFont.registerAll()
    }

    public var body: some Scene {
        WindowGroup {
            MobileRootView()
                .environmentObject(appState)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { MobileBackgroundRefresh.schedule() }
        }
        .backgroundTask(.appRefresh(MobileBackgroundRefresh.taskIdentifier)) {
            await MobileBackgroundRefresh.run()
        }
    }
}

/// Shows sign-in until the Keychain holds the backend key or a reader's
/// session, then the app.
struct MobileRootView: View {
    @EnvironmentObject private var appState: AppState
    @State private var isSignedIn = KeychainService.shared.hasBackendCredential

    var body: some View {
        Group {
            if isSignedIn {
                MobileShellView(onSignOut: signOut)
            } else {
                MobileSignInView { isSignedIn = true }
            }
        }
        .onChange(of: appState.sessionExpired) { _, expired in
            if expired { signOut() }
        }
    }

    private func signOut() {
        appState.stopServer()
        try? KeychainService.shared.deleteBackendAPIKey()
        try? KeychainService.shared.deleteSessionToken()
        OfflineResponseCache.shared.removeAll()
        appState.clearOfflineChanges()
        // Sessions with news sites belong to the person who signed in.
        Task { await AuthenticatedFetcher.clearAllCookies() }
        appState.apiClient = APIClient()
        appState.account = .assumed(for: nil)
        appState.sessionExpired = false
        appState.articles = []
        appState.feeds = []
        appState.selectedArticle = nil
        appState.selectedArticleDetail = nil
        isSignedIn = false
    }
}
#endif
