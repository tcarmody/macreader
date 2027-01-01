#if os(macOS)
import SwiftUI
import DPUI

/// Middle pane: article list with multi-select support
struct ArticleListView: View {
    @EnvironmentObject var appState: AppState
    private var listSelection: Set<Article.ID> {
        get { appState.selectedArticleIds }
        nonmutating set { appState.selectedArticleIds = newValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            if appState.isSearchActive {
                searchScopeBar
                Divider()
            } else if !appState.feeds.isEmpty {
                BriefingBar(briefing: Briefing(feeds: appState.feeds, topics: appState.currentTopics),
                            theme: appState.settings.headlineTheme)
                Divider()
            }

            Group {
                if appState.isLoading && appState.articles.isEmpty {
                    ProgressView("Loading articles...")
                } else if appState.isClusteringLoading {
                    ProgressView("Clustering by topic...")
                } else if appState.groupedArticles.isEmpty {
                    EmptyArticlesView()
                } else {
                    articleList
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle(appState.currentFilterName)
        .navigationSubtitle(appState.statusSubtitle ?? "")
        .onChange(of: appState.selectedArticleIds) { oldSelection, newSelection in
            handleSelectionChange(from: oldSelection, to: newSelection)
        }
        .refreshable {
            try? await appState.refreshFeeds()
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                // Grouping and sort in one control rather than three segments
                // and a menu; both are also in the View menu.
                Menu {
                    Picker("Group By", selection: Binding(
                        get: { appState.groupByMode },
                        set: { newMode in Task { await appState.setGroupByMode(newMode) } }
                    )) {
                        ForEach(GroupByMode.allCases, id: \.self) { mode in
                            Label(mode.label, systemImage: mode.iconName).tag(mode)
                        }
                    }
                    .pickerStyle(.inline)
                    Divider()
                    Picker("Sort", selection: $appState.sortOption) {
                        ForEach(ArticleSortOption.allCases, id: \.self) { option in
                            Text(option.label).tag(option)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("Group by \(appState.groupByMode.label)", systemImage: appState.groupByMode.iconName)
                }
                .helpLabel("Group by \(appState.groupByMode.label), sort \(appState.sortOption.label)")
            }

            ToolbarItemGroup {
                // Bulk actions only for a real multi-selection; one selected
                // article has the reader's own toolbar.
                if appState.selectedArticleIds.count > 1 {
                    selectionToolbar
                }

                // Search in summaries toggle + save search (only visible when searching)
                if !appState.searchQuery.isEmpty {
                    Button {
                        appState.searchIncludeSummaries.toggle()
                        Task { await appState.search(query: appState.searchQuery) }
                    } label: {
                        Label(
                            appState.searchIncludeSummaries ? "Search in summaries" : "Skip summaries",
                            systemImage: appState.searchIncludeSummaries ? "doc.text.magnifyingglass" : "doc.magnifyingglass"
                        )
                    }
                    .helpLabel(appState.searchIncludeSummaries ? "Searching in AI summaries (click to exclude)" : "Not searching in summaries (click to include)")

                    let isPinned = appState.currentSavedSearch != nil
                    Button {
                        Task { await appState.pinCurrentSearch() }
                    } label: {
                        Label("Pin Search", systemImage: isPinned ? "pin.fill" : "pin")
                    }
                    .disabled(!appState.canPinSearch)
                    .helpLabel(isPinned ? "Search already pinned" : "Pin this search (⌥⌘P)")
                }

                // The list's verb: Next Unread (BLUESKY.md). Refresh is on the
                // sidebar's toolbar.
                Button {
                    appState.navigateToNextUnread()
                } label: {
                    Label("Next Unread", systemImage: "chevron.down.circle")
                }
                .disabled(!appState.hasNextUnread)
                .helpLabel("Next Unread (⌥⌘])")

                // More actions menu
                Menu {
                    Button {
                        Task {
                            try? await markCurrentFilterRead()
                        }
                    } label: {
                        Label("Mark All as Read", systemImage: "checkmark.circle")
                    }

                    Divider()

                    if !appState.selectedArticleIds.isEmpty {
                        Button {
                            appState.selectedArticleIds.removeAll()
                            listSelection.removeAll()
                        } label: {
                            Label("Clear Selection", systemImage: "xmark.circle")
                        }
                    }

                    Button {
                        selectAllVisible()
                    } label: {
                        Label("Select All", systemImage: "checkmark.circle.fill")
                    }
                    .keyboardShortcut("a", modifiers: [.command])
                } label: {
                    Label("More Actions", systemImage: "ellipsis.circle")
                }
                .helpLabel("More Actions")
            }
        }
    }

    /// Shows what the current search actually covered. Search is global by
    /// default; narrowing to the selected feed is an explicit, visible choice
    /// rather than something inferred from the sidebar.
    private var searchScopeBar: some View {
        let matchCount = appState.filteredArticles.count

        return HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.caption)
                .foregroundStyle(.secondary)

            Text(matchCount == 1 ? "1 result" : "\(matchCount) results")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()

            if let scopedFeed = appState.searchScopeFeed {
                Picker("Search scope", selection: $appState.searchScopeIsGlobal) {
                    Text("All articles").tag(true)
                    Text(scopedFeed.name).tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 280)
                .helpLabel("Choose whether this search covers every feed or just \(scopedFeed.name)")
            } else {
                Text("across all feeds")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private var articleList: some View {
        ScrollViewReader { proxy in
            List(selection: $appState.selectedArticleIds) {
                ForEach(appState.groupedArticles) { group in
                    Section {
                        ForEach(group.articles) { article in
                            ArticleRow(
                                article: article,
                                isMultiSelected: appState.selectedArticleIds.contains(article.id),
                                storyRole: group.storyRoles[article.id]
                            )
                            .tag(article.id)
                            .id(article.id)
                        }
                    } header: {
                        GroupSectionHeader(
                            group: group,
                            groupByMode: appState.groupByMode,
                            groupIndex: appState.groupedArticles.firstIndex(where: { $0.id == group.id }) ?? 0
                        )
                    }
                }

                // Load more row for pagination
                if appState.hasMoreArticles && !appState.isSearchActive {
                    loadMoreRow
                }
            }
            .listStyle(.inset)
            .animation(.easeInOut(duration: 0.25), value: appState.groupByMode)
            .onChange(of: appState.selectedArticle?.id) { _, newId in
                if let id = newId {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var loadMoreRow: some View {
        HStack {
            Spacer()
            if appState.isLoadingMore {
                ProgressView()
                    .scaleEffect(0.8)
                Text("Loading more...")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Button {
                    Task {
                        await appState.loadMoreArticles()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.circle")
                        Text("Load More Articles")
                    }
                    .font(.callout)
                    .foregroundStyle(.blue)
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.vertical, 12)
        .onAppear {
            // Auto-load more when this row becomes visible
            Task {
                await appState.loadMoreArticles()
            }
        }
    }

    private func handleSelectionChange(from oldSelection: Set<Article.ID>, to newSelection: Set<Article.ID>) {
        // Sync list selection to app state
        appState.selectedArticleIds = newSelection

        // If exactly one item is selected, load its detail
        if newSelection.count == 1, let selectedId = newSelection.first {
            let allArticles = appState.groupedArticles.flatMap { $0.articles }
            if let article = allArticles.first(where: { $0.id == selectedId }) {
                guard appState.selectedArticle?.id != article.id else { return }
                appState.selectedArticle = article
                Task {
                    await appState.loadArticleDetail(for: article)
                }
            }
        } else {
            appState.selectedArticle = nil
            appState.selectedArticleDetail = nil
        }
    }

    @ViewBuilder
    private var selectionToolbar: some View {
        let count = appState.selectedArticleIds.count
        let allRead = appState.selectedArticleIds.allSatisfy { id in
            appState.groupedArticles.flatMap { $0.articles }.first { $0.id == id }?.isRead == true
        }

        Button {
            Task {
                try? await appState.bulkMarkRead(articleIds: Array(appState.selectedArticleIds), isRead: !allRead)
                appState.selectedArticleIds.removeAll()
                listSelection.removeAll()
            }
        } label: {
            Image(systemName: allRead ? "envelope.badge" : "envelope.open")
        }
        .helpLabel(allRead ? "Mark \(count) as Unread" : "Mark \(count) as Read")

        Button {
            appState.selectedArticleIds.removeAll()
            listSelection.removeAll()
        } label: {
            Image(systemName: "xmark.circle")
        }
        .helpLabel("Clear Selection (\(count))")
    }

    private func selectAllVisible() {
        let allIds = appState.groupedArticles.flatMap { $0.articles }.map { $0.id }
        listSelection = Set(allIds)
        appState.selectedArticleIds = Set(allIds)
    }

    private func markCurrentFilterRead() async throws {
        switch appState.selectedFilter {
        case .library: return
        case .all:
            try await appState.markAllRead()
        case .unread:
            try await appState.markAllRead()
        case .today, .bookmarked, .featured, .summarized, .unsummarized, .topic, .savedSearch:
            // Mark all visible articles in this filter as read
            let ids = appState.filteredArticles.map { $0.id }
            try await appState.bulkMarkRead(articleIds: ids)
        case .feed(let feedId):
            try await appState.markFeedRead(feedId: feedId)
        }
    }
}

/// Empty state when no articles with custom illustrations
struct EmptyArticlesView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(spacing: 24) {
            emptyStateIllustration
                .frame(width: 120, height: 120)

            VStack(spacing: 8) {
                Text(emptyTitle)
                    .font(.title2)
                    .fontWeight(.semibold)

                Text(emptyDescription)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 280)
            }

            if appState.feeds.isEmpty {
                Button("Add Feed") {
                    DispatchQueue.main.async {
                        appState.showAddFeed = true
                    }
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button("Refresh") {
                    Task {
                        try? await appState.refreshFeeds()
                    }
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var emptyStateIllustration: some View {
        switch appState.selectedFilter {
        case .all:
            if appState.feeds.isEmpty {
                NoFeedsIllustration()
            } else {
                NoArticlesIllustration()
            }
        case .unread:
            AllCaughtUpIllustration()
        case .today:
            NothingTodayIllustration()
        case .bookmarked:
            NoBookmarksIllustration()
        case .featured:
            FeatureIllustration(systemName: "star")
        case .summarized:
            FeatureIllustration(systemName: FeatureSymbol.summarize)
        case .unsummarized:
            FeatureIllustration(systemName: FeatureSymbol.unsummarized)
        case .topic:
            FeatureIllustration(systemName: FeatureSymbol.topics)
        case .feed, .savedSearch, .library:
            NoArticlesIllustration()
        }
    }

    private var emptyTitle: String {
        switch appState.selectedFilter {
        case .library: return "Library Empty"
        case .all:
            return appState.feeds.isEmpty ? "No Feeds" : "No Articles"
        case .unread:
            return "All Caught Up"
        case .today:
            return "Nothing New Today"
        case .bookmarked:
            return "No Saved Articles"
        case .featured:
            return "No Featured Articles"
        case .summarized:
            return "No Summarized Articles"
        case .unsummarized:
            return "No Unsummarized Articles"
        case .feed:
            return "No Articles"
        case .topic(let label, _):
            return "No Articles in \"\(label)\""
        case .savedSearch(_, let query):
            return "No Results for \"\(query)\""
        }
    }

    private var emptyDescription: String {
        switch appState.selectedFilter {
        case .library: return "Add a URL or document to read it here."
        case .all:
            return appState.feeds.isEmpty
                ? "Add some feeds to get started."
                : "No articles found."
        case .unread:
            return "You've read all your articles."
        case .today:
            return "No articles published today yet."
        case .bookmarked:
            return "Bookmark articles to save them for later."
        case .featured:
            return "Editor-curated stories will appear here."
        case .summarized:
            return "Articles with AI summaries will appear here."
        case .unsummarized:
            return "All articles have been summarized."
        case .feed:
            return "This feed has no articles yet."
        case .topic:
            return "No articles were found in this topic cluster."
        case .savedSearch:
            return "Try a different search term."
        }
    }
}

// MARK: - Empty State Illustrations

/// Illustration for "No Feeds" state - stack of empty documents
struct NoFeedsIllustration: View {
    var body: some View {
        ZStack {
            // Background circle
            Circle()
                .fill(Color.accentColor.opacity(0.1))

            // Stack of papers
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.gray.opacity(0.3))
                .frame(width: 50, height: 60)
                .offset(x: 8, y: 8)
                .rotationEffect(.degrees(5))

            RoundedRectangle(cornerRadius: 6)
                .fill(Color.gray.opacity(0.4))
                .frame(width: 50, height: 60)
                .offset(x: 4, y: 4)
                .rotationEffect(.degrees(2))

            RoundedRectangle(cornerRadius: 6)
                .fill(Color(.controlBackgroundColor))
                .frame(width: 50, height: 60)
                .shadow(radius: 2, y: 1)

            // Plus sign
            Image(systemName: "plus.circle.fill")
                .font(.system(size: 24))
                .foregroundStyle(Color.accentColor)
                .offset(x: 20, y: 20)
        }
    }
}

/// Illustration for "No Articles" state - empty document
struct NoArticlesIllustration: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(Color.gray.opacity(0.1))

            // Document shape
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(.controlBackgroundColor))
                .frame(width: 55, height: 70)
                .shadow(radius: 3, y: 2)

            // Lines representing text
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.gray.opacity(0.3))
                    .frame(width: 35, height: 4)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.gray.opacity(0.2))
                    .frame(width: 30, height: 4)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.gray.opacity(0.2))
                    .frame(width: 35, height: 4)
            }
            .offset(y: -5)
        }
    }
}

/// Illustration for "All Caught Up" state - checkmark celebration
struct AllCaughtUpIllustration: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(Color.green.opacity(0.1))

            // Checkmark circle
            Circle()
                .fill(Color.green.opacity(0.2))
                .frame(width: 60, height: 60)

            Image(systemName: "checkmark")
                .font(.system(size: 36, weight: .bold))
                .foregroundStyle(.green)

            // Celebration dots
            ForEach(0..<6, id: \.self) { i in
                Circle()
                    .fill(Color.green.opacity(0.5))
                    .frame(width: 8, height: 8)
                    .offset(y: -50)
                    .rotationEffect(.degrees(Double(i) * 60))
            }
        }
    }
}

/// Illustration for "Nothing Today" state - calendar/sun
struct NothingTodayIllustration: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(Color.orange.opacity(0.1))

            // Sun rays
            ForEach(0..<8, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.orange.opacity(0.4))
                    .frame(width: 4, height: 12)
                    .offset(y: -40)
                    .rotationEffect(.degrees(Double(i) * 45))
            }

            // Sun center
            Circle()
                .fill(Color.orange.opacity(0.3))
                .frame(width: 50, height: 50)

            // Sleeping face
            Text("z")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.orange)
                .offset(x: 20, y: -15)

            Text("z")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.orange.opacity(0.7))
                .offset(x: 28, y: -25)
        }
    }
}

/// Illustration for "No Bookmarks" state - empty star
struct NoBookmarksIllustration: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(Color.yellow.opacity(0.1))

            // Star outline
            Image(systemName: "star")
                .font(.system(size: 50))
                .foregroundStyle(Color.yellow.opacity(0.4))

            // Dashed circle
            Circle()
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [5, 5]))
                .foregroundStyle(Color.yellow.opacity(0.3))
                .frame(width: 80, height: 80)
        }
    }
}

/// Illustration for the featured, summarized, unsummarized and topic
/// empty states: the filter's own symbol on a quiet disc.
struct FeatureIllustration: View {
    let systemName: String

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.secondary.opacity(0.1))

            Image(systemName: systemName)
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
        }
    }
}

/// The briefing line above the list: the day in the headline face, then
/// what is unread and what it is mostly about. Part of the list pane, not
/// the toolbar, so it follows the pane's text size.
struct BriefingBar: View {
    let briefing: Briefing
    /// Nil under Advanced typefaces: the system font.
    let theme: TypeTheme?
    @Environment(\.paneFontScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(briefing.day)
                .font(theme?.headlineFont(size: 15 * scale)
                      ?? .system(size: 15 * scale, weight: .bold))
            Text([briefing.count, briefing.topics].compactMap { $0 }.joined(separator: " · "))
                .paneFont(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(briefing.spoken)
    }
}

/// Section header for article groups with visual customization based on group type
struct GroupSectionHeader: View {
    let group: ArticleGroup
    let groupByMode: GroupByMode
    let groupIndex: Int

    /// Colors for topic clusters
    private static let topicColors: [Color] = [
        .blue, .purple, .pink, .orange, .green, .teal, .indigo, .mint, .cyan, .red
    ]

    /// Get color for topic cluster based on index
    private var topicColor: Color {
        Self.topicColors[groupIndex % Self.topicColors.count]
    }

    /// Icon for the group based on mode
    private var groupIcon: String {
        switch groupByMode {
        case .date:
            switch group.id {
            case "today": return "sun.max.fill"
            case "yesterday": return "moon.fill"
            case "lastweek": return "calendar"
            default: return "clock"
            }
        case .feed:
            return "newspaper.fill"
        case .topic:
            return FeatureSymbol.topics
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            // Icon with color based on mode
            Group {
                if groupByMode == .topic {
                    // Topic clusters get colored badges
                    Image(systemName: groupIcon)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(topicColor)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                } else {
                    Image(systemName: groupIcon)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            // Title
            Text(group.title)
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(groupByMode == .topic ? topicColor : .primary)

            // Article count badge
            Text("\(group.articles.count)")
                .font(.caption2)
                .fontWeight(.medium)
                .foregroundStyle(groupByMode == .topic ? .white : .secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    groupByMode == .topic
                        ? topicColor.opacity(0.8)
                        : Color.secondary.opacity(0.15)
                )
                .clipShape(Capsule())

            Spacer()

            // Unread count for the group
            let unreadCount = group.articles.filter { !$0.isRead }.count
            if unreadCount > 0 {
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 6, height: 6)
                    Text("\(unreadCount) unread")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// #Preview needs Xcode's macro plugin; off by default. See BUILDING.md.
#if PREVIEWS
#Preview {
    ArticleListView()
        .environmentObject(AppState())
        .frame(width: 350)
}
#endif
#endif
