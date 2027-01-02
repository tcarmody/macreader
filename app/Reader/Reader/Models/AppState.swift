import Foundation
import SwiftUI
import Combine
import CoreSpotlight

/// Main application state manager
///
/// This class is organized into extensions for better maintainability:
/// - AppState+Server.swift - Server management
/// - AppState+Articles.swift - Article operations
/// - AppState+Feeds.swift - Feed operations
/// - AppState+Library.swift - Library and newsletter operations
/// - AppState+Settings.swift - Settings and persistence
/// - AppState+Grouping.swift - Article grouping
/// - AppState+Spotlight.swift - macOS integration (Spotlight, notifications, dock badge)
@MainActor
class AppState: ObservableObject {
    enum SearchScope: String, CaseIterable, Identifiable {
        case articles, library
        var id: Self { self }
        var label: String { rawValue.capitalized }
    }
    enum SyncFeedback: Equatable {
        case newArticles(Int)
        case noChanges
        case failed(String)

        var subtitle: String {
            switch self {
            case .newArticles(let count):
                let label = count == 1 ? "article" : "articles"
                return "\(count) new \(label)"
            case .noChanges: return "Refresh complete — no new articles"
            case .failed(let message): return "Refresh failed — \(message). Retry"
            }
        }
    }
    // MARK: - Published Properties

    @Published var feeds: [Feed] = []
    @Published var articles: [Article] = []
    @Published var selectedFilter: ArticleFilter = .all {
        didSet {
            if oldValue.leavesSearchText(searchQuery, movingTo: selectedFilter) { searchQuery = "" }
        }
    }
    @Published var selectedArticle: Article?
    @Published var selectedArticleDetail: ArticleDetail?
    @Published var searchQuery: String = ""
    @Published var searchScope: SearchScope = .articles
    @Published var searchIncludeSummaries: Bool = true
    /// When true, search covers every feed; when false, only `searchScopeFeedId`.
    @Published var searchScopeIsGlobal: Bool = true
    @Published var currentTopics: [TopicInfo] = []
    @Published var savedSearches: [SavedSearch] = []
    @Published var isPinningSearch: Bool = false
    @Published var isLoading: Bool = false
    @Published var error: String?

    /// Set after an article or Library item is sent to Composer; MainView shows
    /// a confirmation with an "Open in Composer" action, then clears it.
    @Published var composerHandoff: ComposerHandoff?
    @Published var settings: AppSettings = .default

    // Server state
    @Published var serverRunning: Bool = false
    @Published var serverError: String?
    @Published var serverStatus: ServerHealthStatus = .unknown
    @Published var lastRefreshTime: Date?
    @Published var newArticlesSinceLastCheck: Int = 0
    @Published var isSyncing: Bool = false
    @Published var syncFeedback: SyncFeedback?
    private var syncFeedbackTask: Task<Void, Never>?

    // Network state
    let networkMonitor = NetworkMonitor.shared
    @Published var isOffline: Bool = false

    /// One-line transient status surfaced as the window's
    /// `.navigationSubtitle`. Returns nil when nothing notable is
    /// happening; the subtitle slot stays empty.
    var statusSubtitle: String? {
        if !serverRunning { return "Connecting…" }
        if isOffline { return "Offline — reading cached articles" }
        if isSyncing { return "Refreshing feeds…" }
        if let syncFeedback { return syncFeedback.subtitle }
        if isClusteringLoading { return "Clustering topics…" }
        return nil
    }

    func showSyncFeedback(_ feedback: SyncFeedback) {
        syncFeedbackTask?.cancel()
        syncFeedback = feedback
        syncFeedbackTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            self?.syncFeedback = nil
        }
    }

    internal var healthCheckTask: Task<Void, Never>?
    /// iOS: saving the list's articles for offline reading.
    internal var offlineSaveTask: Task<Void, Never>?
    /// iOS: the selected article has no saved copy and there is no network.
    @Published var selectedArticleUnavailableOffline = false
    /// iOS: read and saved states set offline, waiting to be sent, by article id.
    @Published var pendingOfflineChanges: [Int: OfflineChange] = [:]
    internal var offlineChangeStore = OfflineChangeStore.shared
    internal var isSyncingOfflineChanges = false
    private var networkCancellable: AnyCancellable?

    // UI state
    @Published var showAddFeed: Bool = false
    @Published var showImportOPML: Bool = false
    @Published var showQuickOpen: Bool = false
    @Published var showFeedManager: Bool = false
    @Published var groupByMode: GroupByMode = .date
    /// View > Group by Story: same-event articles fold into one thread. Off
    /// by default; the list stays chronological either way.
    @Published var groupByStory: Bool = UserDefaults.standard.bool(forKey: "list.groupByStory") {
        didSet { UserDefaults.standard.set(groupByStory, forKey: "list.groupByStory") }
    }
    @Published var storyThreads = StoryThreads()
    @Published var expandedStories: Set<Int> = []
    @Published var sortOption: ArticleSortOption = .newestFirst
    @Published var isClusteringLoading: Bool = false
    @Published var readerModeEnabled: Bool = false

    // Related links state
    @Published var isLoadingRelated: Bool = false
    @Published var relatedLinksError: String?

    // Pending detail-view tab switch, consumed by ArticleDetailView after the
    // article loads. Used by the article-row context menu to open an article
    // directly on a specific tab (e.g. Chat, Related, AI Summary).
    @Published var pendingDetailTab: DetailTab?
    @Published var pendingReaderCommand: ReaderCommand?
    /// The reader's inspector (Summary, Related, Ask beside the article).
    @Published var inspectorVisible: Bool = UserDefaults.standard.bool(forKey: "reader.inspectorVisible") {
        didSet { UserDefaults.standard.set(inspectorVisible, forKey: "reader.inspectorVisible") }
    }
    /// The text selected in the reader's article, "" when there is none.
    /// Quote to Draft reads it; the Reader menu enables on it.
    @Published var readerSelection: String = ""

    var activeReaderItem: ReaderItem? {
        if showLibrary { return selectedLibraryItemDetail.map(ReaderItem.init(libraryItem:)) }
        return selectedArticleDetail.map { article in
            ReaderItem(article: article, source: feeds.first { $0.id == article.feedId }?.name ?? "Article")
        }
    }

    // Pagination state
    @Published var isLoadingMore: Bool = false
    @Published var hasMoreArticles: Bool = true
    @Published var currentArticleOffset: Int = 0
    static let articlesPageSize: Int = 100

    /// Shortest query that triggers a backend search. Must match the server's
    /// own minimum in `/search`, which rejects anything shorter with a 400.
    static let minSearchQueryLength: Int = 2

    // Server-side grouped articles (for topic/feed modes)
    @Published internal var serverGroupedArticles: [ArticleGroup] = []

    // Multi-selection state
    @Published var selectedFeedIds: Set<Int> = []
    @Published var selectedArticleIds: Set<Int> = []

    // Edit state
    @Published var feedBeingEdited: Feed?

    // Category state
    @Published var collapsedCategories: Set<String> = []

    // Library state
    @Published var libraryItems: [LibraryItem] = []
    @Published var libraryItemCount: Int = 0
    @Published var selectedLibraryItemIds: Set<Int> = []
    @Published var libraryFilterType: LibraryContentType?
    @Published var librarySortOption: ArticleSortOption = .newestFirst
    @Published var isLoadingLibrary = false
    @Published var isLoadingLibraryDetail = false
    internal var libraryLoadID = UUID()
    internal var libraryDetailLoadID = UUID()
    @Published var selectedLibraryItem: LibraryItem?
    @Published var selectedLibraryItemDetail: LibraryItemDetail?
    @Published var showAddToLibrary: Bool = false
    @Published var showLibrary: Bool = false
    @Published var showNewsletterSetup: Bool = false
    @Published var sidebarVisible: Bool = true

    // Feature flow (admin marking an article as Featured)
    @Published var featureFlowArticle: Article?

    // MARK: - Dependencies

    // Recreated when the backend API key changes (see reconnectBackend()).
    var apiClient: APIClient

    // MARK: - Account (see AppState+Account.swift)

    /// The role and paid features of the signed-in account.
    @Published var account: AccountStatus = .assumed(for: BackendCredential.stored())
    /// An admin looking at the app as a reader would see it.
    @Published var viewAsReader: Bool = UserDefaults.standard.bool(forKey: APIClient.viewAsReaderKey)
    /// The backend refused the reader's session: time to sign in again.
    @Published var sessionExpired: Bool = false
    let webSignIn = WebSignIn()
    #if os(macOS)
    let server: PythonServer
    #endif

    // Native macOS services
    internal let notificationService = NotificationService.shared
    internal let spotlightService = SpotlightService.shared
    #if os(macOS)
    internal let dockBadgeService = DockBadgeService.shared
    internal let backgroundRefreshService = BackgroundRefreshService.shared
    #endif

    // MARK: - Computed Properties

    var currentFilterName: String {
        if !searchQuery.isEmpty {
            return "Search: \"\(searchQuery)\""
        }
        switch selectedFilter {
        case .library:
            return "Library"
        case .all:
            return "All Articles"
        case .unread:
            return "Unread"
        case .today:
            return "Today"
        case .bookmarked:
            return "Saved"
        case .featured:
            return "Featured"
        case .summarized:
            return "Summarized"
        case .unsummarized:
            return "Unsummarized"
        case .feed(let id):
            return feeds.first { $0.id == id }?.name ?? "Feed"
        case .topic(let label, _):
            return label
        case .savedSearch(_, let query):
            return "Search: \"\(query)\""
        }
    }

    var groupedArticles: [ArticleGroup] {
        // Search results arrive ranked by relevance. Date grouping and the
        // sidebar sort would scatter the best matches, so keep the backend's
        // order and present them as one list.
        if isSearchActive {
            let results = filteredArticles
            guard !results.isEmpty else { return [] }
            return [ArticleGroup(id: "search-results", title: "Best matches", articles: results)]
        }

        if groupByMode != .date && !serverGroupedArticles.isEmpty {
            return serverGroupedArticles.map { group in
                threaded(ArticleGroup(id: group.id, title: group.title, articles: sortArticles(group.articles)))
            }
        }
        return groupArticlesByDate(filteredArticles).map { group in
            threaded(ArticleGroup(id: group.id, title: group.title, articles: sortArticles(group.articles)))
        }
    }

    /// With Group by Story on, folds a section's same-story articles into
    /// threads. Otherwise the section is returned as it is.
    private func threaded(_ group: ArticleGroup) -> ArticleGroup {
        guard groupByStory, !storyThreads.isEmpty else { return group }
        let arranged = storyThreads.arrange(group.articles, id: \.id, expanded: expandedStories)
        return ArticleGroup(id: group.id, title: group.title, articles: arranged.items, storyRoles: arranged.roles)
    }

    private func sortArticles(_ articles: [Article]) -> [Article] {
        switch sortOption {
        case .newestFirst:
            return articles.sorted { ($0.publishedAt ?? $0.createdAt) > ($1.publishedAt ?? $1.createdAt) }
        case .oldestFirst:
            return articles.sorted { ($0.publishedAt ?? $0.createdAt) < ($1.publishedAt ?? $1.createdAt) }
        case .unreadFirst:
            return articles.sorted { a, b in
                if a.isRead != b.isRead {
                    return !a.isRead
                }
                return (a.publishedAt ?? a.createdAt) > (b.publishedAt ?? b.createdAt)
            }
        case .titleAZ:
            return articles.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .titleZA:
            return articles.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedDescending }
        }
    }

    /// True when the article list is showing backend search results rather than
    /// the contents of a sidebar selection.
    var isSearchActive: Bool {
        if case .savedSearch = selectedFilter { return true }
        return searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).count
            >= Self.minSearchQueryLength
    }

    /// The feed the user could narrow the current search to, if any. Present
    /// whenever a feed is selected in the sidebar, regardless of current scope.
    var searchScopeFeed: Feed? {
        guard case .feed(let id) = selectedFilter else { return nil }
        return feeds.first { $0.id == id }
    }

    /// The feed a scoped search is restricted to, or nil when searching globally.
    var searchScopeFeedId: Int? {
        guard !searchScopeIsGlobal else { return nil }
        return searchScopeFeed?.id
    }

    var filteredArticles: [Article] {
        // Search results are global and already ranked by the backend. Applying
        // the sidebar filter on top would silently drop every match outside the
        // selected feed — results would appear, then vanish when the response
        // landed, which reads as "search only looks in the current folder".
        // Scoping is opt-in and lives in the search request, not here.
        if isSearchActive {
            guard let feedId = searchScopeFeedId else { return articles }
            return articles.filter { $0.feedId == feedId }
        }

        var result = articles

        switch selectedFilter {
        case .library:
            return []
        case .all:
            break
        case .unread:
            break
        case .today:
            let calendar = Calendar.current
            let startOfToday = calendar.startOfDay(for: Date())
            result = result.filter { ($0.publishedAt ?? $0.createdAt) >= startOfToday }
        case .bookmarked:
            result = result.filter { $0.isBookmarked }
        case .featured:
            result = result.filter { $0.isFeatured }
        case .summarized:
            result = result.filter { $0.summaryShort != nil }
        case .unsummarized:
            result = result.filter { $0.summaryShort == nil }
        case .feed(let id):
            result = result.filter { $0.feedId == id }
        case .topic(_, let ids):
            let idSet = Set(ids)
            result = result.filter { idSet.contains($0.id) }
        case .savedSearch:
            break  // articles already populated by search() in AppState+Articles
        }

        // Do NOT apply searchQuery as a local filter here. When search is active,
        // `articles` already contains backend full-text search results (which search
        // title, summary, AND body content). Re-filtering locally by title/summary
        // only would silently drop any result that matched via body content, making
        // results disappear after the API responds.

        return result
    }

    var totalUnreadCount: Int {
        feeds.reduce(0) { $0 + $1.unreadCount }
    }

    var todayArticleCount: Int {
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())
        return articles.filter { ($0.publishedAt ?? $0.createdAt) >= startOfToday }.count
    }

    var featuredArticleCount: Int {
        articles.filter { $0.isFeatured }.count
    }

    /// RSS feeds grouped by category (excludes newsletter feeds and local backing feeds)
    var feedsByCategory: [(category: String?, feeds: [Feed])] {
        // Exclude newsletter and local backing feeds (e.g. Library) from the RSS section
        let rssFeeds = feeds.filter {
            let url = $0.url.absoluteString
            return !url.hasPrefix("newsletter://") && !url.hasPrefix("local://")
        }
        let grouped = Dictionary(grouping: rssFeeds) { $0.category }

        let sortedKeys = grouped.keys.sorted { key1, key2 in
            if key1 == nil { return true }
            if key2 == nil { return false }
            return key1! < key2!
        }

        return sortedKeys.map { key in
            (category: key, feeds: grouped[key]!.sorted { $0.name < $1.name })
        }
    }

    /// Newsletter feeds (feeds with newsletter:// URL scheme)
    var newsletterFeeds: [Feed] {
        feeds.filter { $0.url.absoluteString.hasPrefix("newsletter://") }
            .sorted { $0.name < $1.name }
    }

    /// Total unread count across all newsletter feeds
    var newsletterUnreadCount: Int {
        newsletterFeeds.reduce(0) { $0 + $1.unreadCount }
    }

    var categories: [String] {
        // Exclude "Newsletters" category and any category that only contains local backing feeds
        let rssFeeds = feeds.filter {
            let url = $0.url.absoluteString
            return !url.hasPrefix("newsletter://") && !url.hasPrefix("local://")
        }
        return Set(rssFeeds.compactMap { $0.category })
            .filter { $0 != "Newsletters" }
            .sorted()
    }

    // MARK: - Initialization

    init(apiClient: APIClient? = nil) {
        self.apiClient = apiClient ?? APIClient()
        #if os(macOS)
        self.server = PythonServer()
        #endif

        loadLocalSettings()

        networkCancellable = networkMonitor.$isConnected
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isConnected in
                self?.isOffline = !isConnected
            }
    }

    // MARK: - Data Loading

    func refresh() async {
        isLoading = true
        error = nil

        #if os(iOS)
        // First, so the lists loaded below already have these changes.
        await syncOfflineChanges()
        #endif

        do {
            async let feedsTask = apiClient.getFeeds()
            async let articlesTask = loadArticlesForCurrentFilter()
            async let settingsTask = apiClient.getSettings()

            feeds = try await feedsTask
            articles = try await articlesTask
            settings = settings.adoptingServerFields(from: try await settingsTask)
            #if os(iOS)
            applyOfflineChanges()
            #endif

            let feedURLs = feeds.map { $0.url }
            Task.detached {
                await FaviconService.shared.prefetch(feedURLs: feedURLs)
            }

            updateDockBadge()
            indexArticlesForSpotlight()
            saveListForOffline()
        } catch {
            self.error = error.localizedDescription
        }

        isLoading = false
    }
}
