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

/// Shows sign-in until the backend key is in the Keychain, then the app.
struct MobileRootView: View {
    @EnvironmentObject private var appState: AppState
    @State private var isSignedIn = KeychainService.shared.hasBackendAPIKey

    var body: some View {
        if isSignedIn {
            MobileShellView(onSignOut: signOut)
        } else {
            MobileSignInView { isSignedIn = true }
        }
    }

    private func signOut() {
        appState.stopServer()
        try? KeychainService.shared.deleteBackendAPIKey()
        OfflineResponseCache.shared.removeAll()
        appState.clearOfflineChanges()
        // Sessions with news sites belong to the person who signed in.
        Task { await AuthenticatedFetcher.clearAllCookies() }
        appState.apiClient = APIClient()
        appState.articles = []
        appState.feeds = []
        appState.selectedArticle = nil
        appState.selectedArticleDetail = nil
        isSignedIn = false
    }
}
#endif
