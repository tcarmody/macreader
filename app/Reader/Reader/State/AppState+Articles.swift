import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: - Article Operations
extension AppState {

    func loadArticlesForCurrentFilter(offset: Int = 0) async throws -> [Article] {
        let hideDupes = settings.hideDuplicates
        let limit = Self.articlesPageSize

        switch selectedFilter {
        case .library: return []
        case .all:
            return try await apiClient.getArticles(hideDuplicates: hideDupes, limit: limit, offset: offset)
        case .unread:
            return try await apiClient.getArticles(unreadOnly: true, hideDuplicates: hideDupes, limit: limit, offset: offset)
        case .today:
            let allArticles = try await apiClient.getArticles(hideDuplicates: hideDupes, limit: limit, offset: offset)
            let calendar = Calendar.current
            let startOfToday = calendar.startOfDay(for: Date())
            return allArticles.filter { ($0.publishedAt ?? $0.createdAt) >= startOfToday }
        case .bookmarked:
            return try await apiClient.getArticles(bookmarkedOnly: true, hideDuplicates: hideDupes, limit: limit, offset: offset)
        case .featured:
            return try await apiClient.getArticles(featuredOnly: true, hideDuplicates: hideDupes, limit: limit, offset: offset)
        case .summarized:
            return try await apiClient.getArticles(summarizedOnly: true, hideDuplicates: hideDupes, limit: limit, offset: offset)
        case .unsummarized:
            return try await apiClient.getArticles(summarizedOnly: false, hideDuplicates: hideDupes, limit: limit, offset: offset)
        case .feed(let id):
            return try await apiClient.getArticles(feedId: id, hideDuplicates: hideDupes, limit: limit, offset: offset)
        case .topic:
            return try await apiClient.getArticles(hideDuplicates: hideDupes, limit: limit, offset: offset)
        case .savedSearch(let id, let query):
            // At launch the restored selection arrives before the list does.
            if savedSearches.isEmpty { await loadSavedSearches() }
            // With the search open in the field, the toolbar's summaries toggle wins.
            let saved = searchQuery.isEmpty ? savedSearches.first { $0.id == id } : nil
            return try await apiClient.search(
                query: query, limit: limit,
                includeSummaries: saved?.includeSummaries ?? searchIncludeSummaries
            )
        }
    }

    func reloadArticles() async {
        do {
            // Reset pagination state
            currentArticleOffset = 0
            hasMoreArticles = true

            let newArticles = try await loadArticlesForCurrentFilter()
            articles = newArticles
            #if os(iOS)
            applyOfflineChanges()
            #endif

            // If we got fewer than page size, no more to load
            hasMoreArticles = newArticles.count >= Self.articlesPageSize
            currentArticleOffset = newArticles.count
            saveListForOffline()
        } catch {
            #if os(iOS)
            if error.isOffline {
                // No saved copy of this list: the list says so itself, and
                // the previous filter's rows must not stand in for it.
                articles = []
                hasMoreArticles = false
                return
            }
            #endif
            self.error = error.localizedDescription
        }

        // Refresh sidebar data in background (non-critical)
        await loadCurrentTopics()
        await loadSavedSearches()
    }

    /// Load more articles for infinite scroll pagination
    func loadMoreArticles() async {
        // Search returns one page; another would repeat it or add unrelated articles.
        guard !isLoadingMore && hasMoreArticles && !isSearchActive else { return }

        isLoadingMore = true
        defer { isLoadingMore = false }

        do {
            let moreArticles = try await loadArticlesForCurrentFilter(offset: currentArticleOffset)

            if moreArticles.isEmpty {
                hasMoreArticles = false
            } else {
                // Append new articles, avoiding duplicates
                let existingIds = Set(articles.map { $0.id })
                let uniqueNewArticles = moreArticles.filter { !existingIds.contains($0.id) }
                articles.append(contentsOf: uniqueNewArticles)
                #if os(iOS)
                applyOfflineChanges()
                #endif
                currentArticleOffset += moreArticles.count
                hasMoreArticles = moreArticles.count >= Self.articlesPageSize
            }
        } catch {
            #if os(iOS)
            // Scrolling to the end offline is not worth an alert.
            if error.isOffline { hasMoreArticles = false; return }
            #endif
            self.error = error.localizedDescription
        }
    }

    func loadArticleDetail(for article: Article) async {
        guard !showLibrary, selectedArticle?.id == article.id else { return }
        selectedArticleDetail = nil
        selectedArticleUnavailableOffline = false
        do {
            let detail = try await apiClient.getArticle(id: article.id)
            guard !Task.isCancelled, !showLibrary, selectedArticle?.id == article.id else { return }

            if let content = detail.content, !content.isEmpty {
                Task.detached {
                    let _ = await ImageCacheService.shared.cacheImagesInContent(content)
                }
            }

            selectedArticleDetail = detail
            #if os(iOS)
            if isShowingSavedCopies {
                // A saved copy can be older than the list's row.
                selectedArticleDetail?.isRead = article.isRead
                selectedArticleDetail?.isBookmarked = article.isBookmarked
            }
            applyOfflineChanges()
            #endif

            if settings.markReadOnOpen && !article.isRead {
                // The article is on screen; failing to mark it read (offline,
                // say) is no reason to close it.
                try? await markRead(articleId: article.id)
            }
        } catch {
            if selectedArticle?.id == article.id && !error.isCancellation {
                #if os(iOS)
                if error.isOffline {
                    // The reader says the article isn't saved; no alert.
                    selectedArticleUnavailableOffline = true
                    return
                }
                #endif
                selectedArticle = nil
                self.error = error.localizedDescription
            }
        }
    }

    /// How many of a list's articles are saved for offline reading.
    static let offlineSaveCount = 60

    /// iOS: saves the first articles of the list on screen, so they open
    /// without a network. Search results are skipped, and so is everything
    /// in Low Data Mode. A new list replaces the run in progress.
    func saveListForOffline() {
        #if os(iOS)
        offlineSaveTask?.cancel()
        guard !isSearchActive, !NetworkMonitor.shared.isConstrained else { return }
        let ids = articles.prefix(Self.offlineSaveCount).map(\.id)
        guard !ids.isEmpty else { return }
        let client = apiClient
        offlineSaveTask = Task(priority: .utility) {
            await client.saveArticlesForOffline(ids: ids)
        }
        #endif
    }

    func markRead(articleId: Int, isRead: Bool = true) async throws {
        do {
            try await apiClient.markRead(articleId: articleId, isRead: isRead)
        } catch {
            #if os(iOS)
            if error.isOffline {
                queueOfflineChange(articleIds: [articleId], isRead: isRead)
                return
            }
            #endif
            throw error
        }
        #if os(iOS)
        forgetOfflineChanges(articleIds: [articleId], read: true)
        #endif

        if let index = articles.firstIndex(where: { $0.id == articleId }) {
            articles[index].isRead = isRead
        }
        if selectedArticleDetail?.id == articleId {
            selectedArticleDetail?.isRead = isRead
        }

        feeds = try await apiClient.getFeeds()
        updateDockBadge()
    }

    func toggleBookmark(articleId: Int) async throws {
        let result: APIClient.BookmarkResponse
        do {
            result = try await apiClient.toggleBookmark(articleId: articleId)
        } catch {
            #if os(iOS)
            // Offline: keep the state the user asked for and send it later.
            let current = articles.first(where: { $0.id == articleId })?.isBookmarked
                ?? (selectedArticleDetail?.id == articleId ? selectedArticleDetail?.isBookmarked : nil)
            if error.isOffline, let current {
                queueOfflineChange(articleIds: [articleId], isBookmarked: !current)
                return
            }
            #endif
            throw error
        }
        #if os(iOS)
        forgetOfflineChanges(articleIds: [articleId], bookmark: true)
        #endif

        if let index = articles.firstIndex(where: { $0.id == articleId }) {
            articles[index].isBookmarked = result.isBookmarked
        }
        if selectedArticleDetail?.id == articleId {
            selectedArticleDetail?.isBookmarked = result.isBookmarked
        }
    }

    /// Open the Feature dialog for the given article (or use the currently-loaded list version).
    func beginFeatureFlow(for article: Article) {
        featureFlowArticle = articles.first(where: { $0.id == article.id }) ?? article
    }

    func featureArticle(articleId: Int, note: String?) async throws {
        let detail = try await apiClient.featureArticle(articleId: articleId, note: note)
        applyFeaturedState(from: detail)
    }

    func unfeatureArticle(articleId: Int) async throws {
        let detail = try await apiClient.unfeatureArticle(articleId: articleId)
        applyFeaturedState(from: detail)
    }

    private func applyFeaturedState(from detail: ArticleDetail) {
        if let index = articles.firstIndex(where: { $0.id == detail.id }) {
            articles[index].isFeatured = detail.isFeatured
            articles[index].featuredAt = detail.featuredAt
            articles[index].featuredNote = detail.featuredNote
        }
        if selectedArticleDetail?.id == detail.id {
            selectedArticleDetail?.isFeatured = detail.isFeatured
            selectedArticleDetail?.featuredAt = detail.featuredAt
            selectedArticleDetail?.featuredNote = detail.featuredNote
        }
        // The cap may have evicted other articles. Refetch list cheaply when on Featured.
        if case .featured = selectedFilter {
            Task { await reloadArticles() }
        }
    }

    func summarizeArticle(articleId: Int) async throws {
        try await apiClient.summarizeArticle(articleId: articleId)

        for _ in 0..<60 {
            try await Task.sleep(nanoseconds: 1_000_000_000)

            let detail = try await apiClient.getArticle(id: articleId)
            if detail.summaryFull != nil || detail.summaryError != nil {
                if selectedArticleDetail?.id == articleId {
                    self.selectedArticleDetail = detail
                }
                // The backend records why a background summarization failed
                if detail.summaryFull == nil, let message = detail.summaryError {
                    throw SummarizationError(message: message)
                }
                return
            }
        }

        let detail = try await apiClient.getArticle(id: articleId)
        if selectedArticleDetail?.id == articleId {
            self.selectedArticleDetail = detail
        }
    }

    func fetchArticleContent(articleId: Int) async throws {
        let detail = try await apiClient.fetchArticleContent(articleId: articleId)
        if selectedArticle?.id == articleId && !showLibrary { selectedArticleDetail = detail }
    }

    #if os(macOS)
    func fetchArticleContentAuthenticated(articleId: Int, url: URL) async throws {
        let fetcher = await MainActor.run { AuthenticatedFetcher() }
        let result = await fetcher.fetch(url: url)

        if result.success {
            let detail = try await apiClient.extractFromHTML(
                articleId: articleId,
                html: result.html,
                url: result.finalURL.absoluteString
            )
            if selectedArticle?.id == articleId && !showLibrary { selectedArticleDetail = detail }
        } else {
            throw APIError.networkError(result.error ?? "Failed to fetch page with authentication")
        }
    }
    #endif

    func loadRelatedLinks(for articleId: Int) async {
        isLoadingRelated = true

        do {
            // Trigger related links fetch
            try await apiClient.findRelatedLinks(articleId: articleId)

            // Poll for completion (wait for background task to finish - success or error)
            for _ in 0..<30 {  // Poll for up to 30 seconds
                try await Task.sleep(nanoseconds: 1_000_000_000)  // 1 second

                let detail = try await apiClient.getArticle(id: articleId)
                // Stop polling when we get either results OR an error
                if detail.relatedLinks != nil || detail.relatedLinksError != nil {
                    if selectedArticleDetail?.id == articleId {
                        selectedArticleDetail = detail
                    }
                    isLoadingRelated = false
                    return
                }
            }

            // Timeout - reload anyway to show what we have
            let detail = try await apiClient.getArticle(id: articleId)
            if selectedArticleDetail?.id == articleId {
                selectedArticleDetail = detail
            }
        } catch {
            // Network error during API call - reload article to show any server-side error
            if let detail = try? await apiClient.getArticle(id: articleId),
               selectedArticleDetail?.id == articleId {
                selectedArticleDetail = detail
            }
        }

        isLoadingRelated = false
    }

    /// Select an article, load its detail, and switch the detail view to a
    /// specific tab. Used by the article-row context menu to jump straight to
    /// Chat / Related / AI tabs. Tab-specific side effects (kicking off a
    /// summary, fetching related links) are handled by ArticleDetailView when
    /// it observes `pendingDetailTab`.
    func openArticle(_ article: Article, tab: DetailTab) async {
        selectedArticle = article
        selectedArticleIds = [article.id]
        await loadArticleDetail(for: article)
        pendingDetailTab = tab
    }

    /// Fire-and-forget summarization request. For regenerate flow, the row
    /// badge / detail view will update on next poll — we don't block or show a
    /// progress indicator in the list.
    func triggerSummarization(articleId: Int) {
        Task {
            try? await apiClient.summarizeArticle(articleId: articleId)
        }
    }

    /// Send an article to the Composer research workbench. Updates the local
    /// article cache so the "In Composer" state is reflected immediately.
    @discardableResult
    func promoteArticleToComposer(articleId: Int) async throws -> APIClient.PromoteToComposerResponse {
        let response = try await apiClient.promoteToComposer(articleId: articleId)
        let now = ISO8601DateFormatter().string(from: Date())
        if selectedArticleDetail?.id == articleId {
            selectedArticleDetail?.promotedToComposer = now
        }
        if let index = articles.firstIndex(where: { $0.id == articleId }) {
            articles[index].promotedToComposer = now
        }
        composerHandoff = ComposerHandoff(response: response)
        return response
    }

    /// Applies one of the View menu's layouts. Quoting and Writing also ask
    /// Composer for its draft window; Writing switches to it.
    func apply(_ layout: ReaderLayout) {
        switch layout {
        case .reading:
            readerModeEnabled = false
            sidebarVisible = true
        case .quoting:
            readerModeEnabled = true
            openInComposer(layout.draftWindowLink, activating: false)
        case .writing:
            openInComposer(layout.draftWindowLink, activating: true)
        }
        #if os(macOS)
        tileMainWindow(for: layout)
        #endif
    }

    #if os(macOS)
    /// Quoting and Writing tile the two apps: this window takes the left of
    /// the screen and Composer's draft window the rest.
    private func tileMainWindow(for layout: ReaderLayout) {
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow,
              let visible = (window.screen ?? NSScreen.main)?.visibleFrame,
              let frame = layout.readerFrame(in: visible)
        else { return }
        window.setFrame(frame, display: true, animate: true)
    }
    #endif

    /// Hands a `composer://` link to Composer, preferring a copy that is
    /// already open over whichever one LaunchServices would pick. Returns
    /// whether Composer took it.
    @discardableResult
    func openInComposer(_ link: URL?, activating: Bool) -> Task<Bool, Never> {
        Task {
            guard let link else { return false }
            #if os(macOS)
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = activating
            let running = NSRunningApplication
                .runningApplications(withBundleIdentifier: ComposerQuoteLink.composerBundleID)
                .first?.bundleURL
            return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                if let running {
                    NSWorkspace.shared.open([link], withApplicationAt: running, configuration: configuration) { _, error in
                        continuation.resume(returning: error == nil)
                    }
                } else {
                    NSWorkspace.shared.open(link, configuration: configuration) { _, error in
                        continuation.resume(returning: error == nil)
                    }
                }
            }
            #else
            // iOS: added with the iOS views
            _ = link
            return false
            #endif
        }
    }

    /// Quote to Draft: sends the selected passage to Composer, which appends
    /// it to its current draft as a blockquote cited to this article.
    ///
    /// The passage travels as a `composer://quote` link, not through the
    /// backend: drafts are written only by the Composer on this Mac (its
    /// cloud copy is read-only), and that is the app the link reaches.
    /// The article is sent to Composer first so the draft can list it as a
    /// source; the quote still goes, cited by its link, if that fails.
    func quoteToDraft(item: ReaderItem, selection: String) async throws {
        let sent: APIClient.PromoteToComposerResponse?
        if item.origin == .library {
            sent = try? await promoteLibraryItemToComposer(itemId: item.itemID)
        } else {
            sent = try? await promoteArticleToComposer(articleId: item.itemID)
        }
        composerHandoff = nil
        guard let link = ComposerQuoteLink.url(
            text: selection, articleURL: item.url, title: item.title, composerItemID: sent?.composerId
        ) else { return }
        // Composer takes the quote in the background; the reader keeps focus.
        let opened = await openInComposer(link, activating: false).value
        guard opened else { throw ComposerQuoteLink.Failure.composerUnavailable }
        composerHandoff = .quote
    }

    // MARK: - Bulk Article Actions

    func bulkMarkRead(articleIds: [Int], isRead: Bool = true) async throws {
        guard !articleIds.isEmpty else { return }

        do {
            try await apiClient.bulkMarkRead(articleIds: articleIds, isRead: isRead)
        } catch {
            #if os(iOS)
            if error.isOffline {
                queueOfflineChange(articleIds: articleIds, isRead: isRead)
                return
            }
            #endif
            throw error
        }
        #if os(iOS)
        forgetOfflineChanges(articleIds: articleIds, read: true)
        #endif

        for articleId in articleIds {
            if let index = articles.firstIndex(where: { $0.id == articleId }) {
                articles[index].isRead = isRead
            }
        }
        if let detail = selectedArticleDetail, articleIds.contains(detail.id) {
            selectedArticleDetail?.isRead = isRead
        }

        feeds = try await apiClient.getFeeds()
        updateDockBadge()
    }

    func markFeedRead(feedId: Int, isRead: Bool = true) async throws {
        try await apiClient.markFeedRead(feedId: feedId, isRead: isRead)

        for i in articles.indices where articles[i].feedId == feedId {
            articles[i].isRead = isRead
        }
        if let detail = selectedArticleDetail, detail.feedId == feedId {
            selectedArticleDetail?.isRead = isRead
        }

        feeds = try await apiClient.getFeeds()
        updateDockBadge()
    }

    func markAllRead(isRead: Bool = true) async throws {
        try await apiClient.markAllRead(isRead: isRead)

        for i in articles.indices {
            articles[i].isRead = isRead
        }
        selectedArticleDetail?.isRead = isRead

        feeds = try await apiClient.getFeeds()
        updateDockBadge()
    }

    // MARK: - Saved Searches

    func loadSavedSearches() async {
        do {
            savedSearches = try await apiClient.getSavedSearches()
        } catch {
            // Non-critical — sidebar just won't show saved searches section
        }
    }

    /// The pinned search on screen: the one matching the search field, or the
    /// sidebar selection when the field is empty.
    var currentSavedSearch: SavedSearch? {
        if searchQuery.isEmpty, case .savedSearch(let id, _) = selectedFilter {
            return savedSearches.first { $0.id == id }
        }
        return savedSearches.first {
            $0.matches(query: searchQuery, includeSummaries: searchIncludeSummaries)
        }
    }

    /// Pinned searches cover articles only, so there is nothing to pin in the Library.
    var canPinSearch: Bool {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return !showLibrary && searchScope == .articles && !isPinningSearch
            && query.count >= Self.minSearchQueryLength && currentSavedSearch == nil
    }

    func pinCurrentSearch() async {
        guard canPinSearch else { return }
        isPinningSearch = true
        defer { isPinningSearch = false }
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let saved = try await apiClient.createSavedSearch(
                name: query,
                query: query,
                includeSummaries: searchIncludeSummaries
            )
            savedSearches.append(saved)
            // Take the server's order, which the web app shows too.
            await loadSavedSearches()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func deleteSavedSearch(id: Int) async {
        do {
            try await apiClient.deleteSavedSearch(id: id)
        } catch APIError.serverError(404, _) {
            // Already unpinned, perhaps in the web app.
        } catch {
            self.error = error.localizedDescription
            return
        }
        savedSearches.removeAll { $0.id == id }
        if case .savedSearch(id, _) = selectedFilter { selectedFilter = .all }
    }

    /// Opens a pinned search from a click or the menu. Selecting it is enough:
    /// the sidebar runs whatever becomes selected. If it is selected already,
    /// run it again, since the search field may have been edited since.
    func openSavedSearch(_ saved: SavedSearch) {
        if selectedFilter == saved.filter {
            Task { await runSavedSearch(saved) }
        } else {
            selectedFilter = saved.filter
        }
    }

    /// Fills the search field from a pinned search that is now selected, and runs it.
    func runSavedSearch(_ saved: SavedSearch) async {
        searchScope = .articles
        searchIncludeSummaries = saved.includeSummaries
        searchQuery = saved.query
        await search(query: saved.query)

        // The server sorts by last use; move it up here too once that's recorded.
        do {
            try await apiClient.touchSavedSearch(id: saved.id)
        } catch {
            return  // Only the order is at stake.
        }
        if let index = savedSearches.firstIndex(where: { $0.id == saved.id }) {
            savedSearches.insert(savedSearches.remove(at: index), at: 0)
        }
    }

    // MARK: - Topics

    func loadCurrentTopics() async {
        do {
            currentTopics = try await apiClient.getCurrentTopics()
        } catch {
            // Non-critical — sidebar just won't show topics section
        }
    }

    // MARK: - Search

    func search(query: String) async {
        if searchScope == .library {
            await loadLibraryItems()
            return
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= Self.minSearchQueryLength else {
            // Leaving search returns to global scope, so the next search doesn't
            // silently inherit a narrowing the user set up for a previous one.
            searchScopeIsGlobal = true
            await reloadArticles()
            return
        }

        do {
            let results = try await apiClient.search(
                query: trimmed,
                limit: Self.articlesPageSize,
                includeSummaries: searchIncludeSummaries
            )
            // A newer keystroke may have superseded us while the request was in
            // flight; that task owns the results now.
            guard !Task.isCancelled else { return }
            guard searchScope == .articles, searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed else { return }
            articles = results
        } catch {
            // Editing the query cancels the in-flight request. That's the system
            // doing what we asked, not a failure — never surface it.
            guard !error.isCancellation else { return }
            self.error = error.localizedDescription
        }
    }

    // MARK: - Navigation

    /// Navigate to the next article in the list
    func navigateToNextArticle() {
        if showLibrary { navigateLibrary(by: 1); return }
        let allArticles = groupedArticles.flatMap { $0.articles }
        guard !allArticles.isEmpty else { return }

        if let currentId = selectedArticle?.id,
           let currentIndex = allArticles.firstIndex(where: { $0.id == currentId }) {
            let newIndex = min(currentIndex + 1, allArticles.count - 1)
            let article = allArticles[newIndex]
            selectedArticle = article
            selectedArticleIds = [article.id]
            Task {
                await loadArticleDetail(for: article)
            }
        } else {
            // No current selection, start at first
            let article = allArticles[0]
            selectedArticle = article
            selectedArticleIds = [article.id]
            Task {
                await loadArticleDetail(for: article)
            }
        }
    }

    /// Navigate to the previous article in the list
    func navigateToPreviousArticle() {
        if showLibrary { navigateLibrary(by: -1); return }
        let allArticles = groupedArticles.flatMap { $0.articles }
        guard !allArticles.isEmpty else { return }

        if let currentId = selectedArticle?.id,
           let currentIndex = allArticles.firstIndex(where: { $0.id == currentId }) {
            let newIndex = max(currentIndex - 1, 0)
            let article = allArticles[newIndex]
            selectedArticle = article
            selectedArticleIds = [article.id]
            Task {
                await loadArticleDetail(for: article)
            }
        } else {
            // No current selection, start at last
            let article = allArticles[allArticles.count - 1]
            selectedArticle = article
            selectedArticleIds = [article.id]
            Task {
                await loadArticleDetail(for: article)
            }
        }
    }

    /// Selects the next unread article after the selection, wrapping to the
    /// top of the list. Does nothing when everything shown is read.
    func navigateToNextUnread() {
        guard !showLibrary else { return }
        let all = groupedArticles.flatMap { $0.articles }
        let start = (all.firstIndex { $0.id == selectedArticle?.id } ?? -1) + 1
        guard let next = (all[start...] + all[..<start]).first(where: { !$0.isRead }) else { return }
        selectedArticle = next
        selectedArticleIds = [next.id]
        Task { await loadArticleDetail(for: next) }
    }

    /// Whether the list shows an unread article other than the selection.
    var hasNextUnread: Bool {
        !showLibrary && groupedArticles.contains { $0.articles.contains { !$0.isRead && $0.id != selectedArticle?.id } }
    }

    // MARK: - Copy & Share Operations

    /// Copy article title to clipboard
    func copyArticleTitle() {
        guard let article = selectedArticle else { return }
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(article.title, forType: .string)
        #endif
    }

    /// Copy article summary to clipboard
    func copyArticleSummary() {
        guard let detail = selectedArticleDetail,
              let summary = detail.summaryFull ?? detail.summaryShort else { return }
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(summary, forType: .string)
        #endif
    }

    /// Share article using native macOS sharing
    func shareArticle() {
        guard let article = selectedArticle else { return }

        // Prepare share items
        var items: [Any] = [article.originalUrl]

        // Add summary text if available
        if let detail = selectedArticleDetail,
           let summary = detail.summaryFull ?? detail.summaryShort, !summary.isEmpty {
            let shareText = "\(article.title)\n\n\(summary)\n\n\(article.originalUrl.absoluteString)"
            items.append(shareText)
        }

        #if os(macOS)
        // Show share picker
        let picker = NSSharingServicePicker(items: items)

        // Find the key window and position the picker
        if let window = NSApp.keyWindow,
           let contentView = window.contentView {
            picker.show(relativeTo: .zero, of: contentView, preferredEdge: .minY)
        }
        #endif
    }
}

/// A summarization the backend tried and recorded as failed (articles.summary_error).
struct SummarizationError: LocalizedError, Sendable {
    let message: String
    var errorDescription: String? { message }
}
