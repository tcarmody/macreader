#if os(iOS)
import SwiftUI
import DPUI

/// The article list: the same sections the Mac list shows (by date, or the
/// backend's ranked search results), with the summary preview in each row.
struct MobileArticleListView: View {
    @EnvironmentObject private var appState: AppState
    @Binding var selectedArticleID: Article.ID?
    @Environment(\.openURL) private var openURL
    @State private var confirmMarkAllRead = false
    @State private var searchTask: Task<Void, Never>?
    /// True from a keystroke until its search has answered. The rows on
    /// screen are the previous list until then, so they are hidden.
    @State private var searchPending = false

    private var isSearching: Bool {
        appState.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).count >= AppState.minSearchQueryLength
    }

    /// The unread articles this list has loaded. Mark All as Read covers
    /// these, not articles further down that haven't been fetched.
    private var unreadIDs: [Int] {
        appState.groupedArticles.flatMap(\.articles).filter { !$0.isRead }.map(\.id)
    }

    var body: some View {
        List(selection: $selectedArticleID) {
            if !isSearching, !searchPending, !appState.groupedArticles.isEmpty {
                MobileBriefingLine(briefing: Briefing(feeds: appState.feeds, topics: appState.currentTopics),
                                   theme: appState.settings.headlineTheme)
                    .listRowSeparator(.hidden, edges: .top)
                    .selectionDisabled()
            }
            ForEach(searchPending ? [] : appState.groupedArticles) { group in
                Section(group.title) {
                    ForEach(group.articles) { article in
                        MobileArticleRow(article: article,
                                         source: sourceName(for: article),
                                         density: appState.settings.listDensity,
                                         headlineTheme: appState.settings.headlineTheme)
                            .tag(article.id)
                            .onAppear { loadMoreIfLast(article) }
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                MobileReadButton(article: article)
                                    .tint(.accentColor)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                MobileSaveButton(article: article)
                                    .tint(.orange)
                                MobileFeatureButton(article: article)
                                    .tint(.yellow)
                            }
                            .contextMenu {
                                MobileReadButton(article: article)
                                MobileSaveButton(article: article)
                                MobileFeatureButton(article: article)
                                Divider()
                                ShareLink(item: article.originalUrl,
                                          subject: Text(article.displayTitle)) {
                                    Label("Share…", systemImage: "square.and.arrow.up")
                                }
                                Button {
                                    openURL(article.originalUrl)
                                } label: {
                                    Label("Open in Safari", systemImage: "safari")
                                }
                            }
                    }
                }
            }

            if appState.isLoadingMore {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .navigationTitle(appState.currentFilterName)
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if searchPending {
                ProgressView()
                    .accessibilityLabel("Searching")
            } else if appState.groupedArticles.isEmpty {
                if appState.isLoading || (!appState.serverRunning && !appState.isShowingSavedCopies) {
                    ProgressView()
                } else if isSearching {
                    ContentUnavailableView.search(text: appState.searchQuery)
                } else if appState.isShowingSavedCopies {
                    ContentUnavailableView("Not Saved for Offline",
                                           systemImage: "wifi.slash",
                                           description: Text("Reader can't reach the backend, and this list wasn't loaded before."))
                } else {
                    ContentUnavailableView("No Articles",
                                           systemImage: "tray",
                                           description: Text("Nothing in \(appState.currentFilterName) yet."))
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if appState.isShowingSavedCopies && !appState.groupedArticles.isEmpty {
                Label(offlineNotice, systemImage: "wifi.slash")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Spacing.xsmall)
                    .background(.bar)
            }
        }
        .refreshable {
            // A refresh during a search runs the search again; reloading the
            // sidebar's filter would replace the results.
            if isSearching {
                await appState.search(query: appState.searchQuery)
            } else {
                await appState.reloadArticles()
            }
        }
        // Search is global, as on the Mac: it covers every feed whatever the
        // sidebar has selected.
        .searchable(text: $appState.searchQuery, prompt: "Search all articles")
        .autocorrectionDisabled()
        .onChange(of: appState.searchQuery) { _, query in
            searchTask?.cancel()
            searchPending = true
            searchTask = Task {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                await appState.search(query: query)
                // A newer keystroke owns the flag if this one was cancelled.
                guard !Task.isCancelled else { return }
                searchPending = false
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        confirmMarkAllRead = true
                    } label: {
                        Label("Mark All as Read", systemImage: "checkmark.circle")
                    }
                    .disabled(unreadIDs.isEmpty)
                    if appState.canPinSearch {
                        Button {
                            Task { await appState.pinCurrentSearch() }
                        } label: {
                            Label("Pin Search", systemImage: "pin")
                        }
                    } else if isSearching, let pinned = appState.currentSavedSearch {
                        Button {
                            Task { await appState.deleteSavedSearch(id: pinned.id) }
                        } label: {
                            Label("Unpin Search", systemImage: "pin.slash")
                        }
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog("Mark All as Read",
                            isPresented: $confirmMarkAllRead,
                            titleVisibility: .visible) {
            Button("Mark \(unreadIDs.count) as Read") {
                let ids = unreadIDs
                appState.performAction { try await appState.bulkMarkRead(articleIds: ids) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This marks the unread articles loaded in \(appState.currentFilterName) as read.")
        }
    }

    private var offlineNotice: String {
        let waiting = appState.pendingOfflineChanges.count
        switch waiting {
        case 0: return "Offline. Showing saved articles."
        case 1: return "Offline. 1 change will sync when you're connected."
        default: return "Offline. \(waiting) changes will sync when you're connected."
        }
    }

    private func sourceName(for article: Article) -> String {
        appState.feeds.first { $0.id == article.feedId }?.name ?? ""
    }

    private func loadMoreIfLast(_ article: Article) {
        guard article.id == appState.articles.last?.id else { return }
        Task { await appState.loadMoreArticles() }
    }
}

/// One article: source and age, headline, and the summary's first point,
/// with the story's lead image beside them when it has one.
struct MobileArticleRow: View {
    let article: Article
    let source: String
    let density: ListDensity
    /// Nil under Advanced typefaces: the system headline.
    var headlineTheme: TypeTheme? = nil

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// No picture in the compact list, nor at the accessibility text sizes,
    /// where it would leave the headline a few letters per line.
    private var pictureURL: URL? {
        density == .compact || dynamicTypeSize.isAccessibilitySize ? nil : article.featuredImageURL
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xsmall) {
            HStack(spacing: Spacing.xsmall) {
                if !article.isRead {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                }
                // The source as a small kicker. Read rows drop the color, so
                // the unread ones stand out down the list.
                Text(source)
                    .fontWeight(.semibold)
                    .foregroundStyle(article.isRead ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.accentColor))
                    .lineLimit(1)
                Spacer(minLength: Spacing.small)
                if article.isFeatured {
                    Image(systemName: "star.fill")
                        .accessibilityLabel("Featured")
                }
                if article.isBookmarked {
                    Image(systemName: "bookmark.fill")
                        .accessibilityLabel("Saved")
                }
                Text(article.timeAgo)
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            HStack(alignment: .top, spacing: Spacing.medium) {
                VStack(alignment: .leading, spacing: Spacing.xsmall) {
                    Text(article.displayTitle)
                        .modifier(MobileRowHeadlineFont(theme: headlineTheme, isRead: article.isRead))
                        .foregroundStyle(article.isRead ? .secondary : .primary)
                        .lineLimit(3)

                    if density.showSummaryPreview, let preview = article.summaryPreview {
                        Text(preview)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)

                if let pictureURL {
                    MobileStoryThumbnail(url: pictureURL)
                }
            }
        }
        .padding(.vertical, density.verticalPadding)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(article.isRead ? "Read" : "Unread")
    }
}
#endif
