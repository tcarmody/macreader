#if os(iOS)
import SwiftUI
import DPUI

/// The article list: the same sections the Mac list shows (by date, or the
/// backend's ranked search results), with the summary preview in each row.
struct MobileArticleListView: View {
    @EnvironmentObject private var appState: AppState
    @Binding var selectedArticleID: Article.ID?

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
