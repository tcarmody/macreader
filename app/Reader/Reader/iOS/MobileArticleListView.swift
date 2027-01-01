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

    /// The unread articles this list has loaded. Mark All as Read covers
    /// these, not articles further down that haven't been fetched.
    private var unreadIDs: [Int] {
        appState.groupedArticles.flatMap(\.articles).filter { !$0.isRead }.map(\.id)
    }

    var body: some View {
        List(selection: $selectedArticleID) {
            ForEach(appState.groupedArticles) { group in
                Section(group.title) {
                    ForEach(group.articles) { article in
                        MobileArticleRow(article: article,
                                         source: sourceName(for: article),
                                         density: appState.settings.listDensity)
                            .tag(article.id)
                            .onAppear { loadMoreIfLast(article) }
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                MobileReadButton(article: article)
                                    .tint(.accentColor)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                MobileSaveButton(article: article)
                                    .tint(.orange)
                            }
                            .contextMenu {
                                MobileReadButton(article: article)
                                MobileSaveButton(article: article)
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
            if appState.groupedArticles.isEmpty {
                if appState.isLoading || !appState.serverRunning {
                    ProgressView()
                } else {
                    ContentUnavailableView("No Articles",
                                           systemImage: "tray",
                                           description: Text("Nothing in \(appState.currentFilterName) yet."))
                }
            }
        }
        .refreshable {
            await appState.reloadArticles()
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

    private func sourceName(for article: Article) -> String {
        appState.feeds.first { $0.id == article.feedId }?.name ?? ""
    }

    private func loadMoreIfLast(_ article: Article) {
        guard article.id == appState.articles.last?.id else { return }
        Task { await appState.loadMoreArticles() }
    }
}

/// One article: source and age, headline, and the summary's first point.
struct MobileArticleRow: View {
    let article: Article
    let source: String
    let density: ListDensity

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xsmall) {
            HStack(spacing: Spacing.xsmall) {
                if !article.isRead {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                }
                Text(source)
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

            Text(article.displayTitle)
                .font(.headline)
                .fontWeight(article.isRead ? .regular : .semibold)
                .foregroundStyle(article.isRead ? .secondary : .primary)
                .lineLimit(3)

            if density.showSummaryPreview, let preview = article.summaryPreview {
                Text(preview)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
        .padding(.vertical, density.verticalPadding)
        .accessibilityElement(children: .combine)
        .accessibilityValue(article.isRead ? "Read" : "Unread")
    }
}
#endif
