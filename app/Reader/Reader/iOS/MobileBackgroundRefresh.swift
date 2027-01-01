#if os(iOS)
import Foundation
import BackgroundTasks

/// Background refresh: when iOS gives the app a turn, it loads the sidebar
/// and the first page of All Articles and Unread. The API client saves each
/// reply, so the lists are there to read on opening, with or without a
/// network. iOS decides when and how often this runs; it is never promised.
enum MobileBackgroundRefresh {
    /// Also listed under BGTaskSchedulerPermittedIdentifiers in project.yml.
    static let taskIdentifier = "com.tcarmody.Reader.refresh"

    /// No sooner than an hour after the app was last on screen.
    static let minimumInterval: TimeInterval = 60 * 60

    /// Asks iOS for a turn. Called each time the app leaves the screen.
    static func schedule() {
        guard KeychainService.shared.hasBackendAPIKey else { return }
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: minimumInterval)
        // Refused in the Simulator and when Background App Refresh is off.
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Loads what the app shows first. The requests match the ones the app
    /// makes, so the saved replies are the ones it will look for.
    static func run() async {
        guard KeychainService.shared.hasBackendAPIKey else { return }
        schedule()
        let client = APIClient()
        let limit = AppState.articlesPageSize
        do {
            let server = try await client.getSettings()
            let hideDuplicates = AppSettings.default.adoptingServerFields(from: server).hideDuplicates
            _ = try await client.getFeeds()
            _ = try await client.getArticles(hideDuplicates: hideDuplicates, limit: limit)
            _ = try await client.getArticles(unreadOnly: true, hideDuplicates: hideDuplicates, limit: limit)
        } catch {
            // Nothing to show anyone; the next turn tries again.
        }
    }
}
#endif
