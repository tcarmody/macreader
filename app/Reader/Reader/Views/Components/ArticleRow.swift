#if os(macOS)
import SwiftUI

/// Article row with inline summary preview and multi-select support
struct ArticleRow: View {
    let article: Article
    var isMultiSelected: Bool = false
    /// Set when Group by Story folds this article into a thread.
    var storyRole: StoryRole? = nil
    @EnvironmentObject var appState: AppState

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            if case .member = storyRole {
                // Under its lead, as Mail indents a conversation's messages.
                Color.clear.frame(width: 14, height: 1).accessibilityHidden(true)
            }
            row
            if case .lead(let story, let count, let isExpanded) = storyRole {
                Button { appState.toggleStory(story) } label: {
                    HStack(spacing: 2) {
                        Text("\(count)").monospacedDigit()
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .helpLabel(isExpanded ? "Hide the other \(count - 1) on this story" : "Show all \(count) on this story")
                .accessibilityLabel("\(count) articles on this story")
                .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            }
        }
    }

    private var row: some View {
        ReaderRow(title: article.displayTitle,
                  source: feedName(for: article.feedId) ?? "Article",
                  faviconURL: appState.feeds.first { $0.id == article.feedId }?.url ?? article.url,
                  imageURL: appState.selectedFilter == .featured ? article.featuredImageURL : nil,
                  time: article.timeAgo, preview: article.summaryPreview,
                  isRead: article.isRead, isBookmarked: article.isBookmarked,
                  isFeatured: article.isFeatured, hasSummary: article.summaryShort != nil,
                  hasRelated: (article.relatedLinkCount ?? 0) > 0, hasChat: article.hasChat == true,
                  isInComposer: article.promotedToComposer != nil)
            .contextMenu { articleContextMenu }
    }

    @ViewBuilder
    private var articleContextMenu: some View {
        let hasSelection = !appState.selectedArticleIds.isEmpty
        let isInSelection = appState.selectedArticleIds.contains(article.id)
        let effectiveIds = hasSelection && isInSelection ? Array(appState.selectedArticleIds) : [article.id]
        let count = effectiveIds.count

        // Open in browser - only for single article
        if count == 1 {
            Button {
                NSWorkspace.shared.open(article.url)
            } label: {
                Label("Open in Browser", systemImage: "safari")
            }

            Divider()
        }

        // Mark as read/unread
        Button {
            Task {
                if count == 1 {
                    try? await appState.markRead(articleId: article.id, isRead: !article.isRead)
                } else {
                    // For bulk, mark all as read
                    try? await appState.bulkMarkRead(articleIds: effectiveIds, isRead: true)
                    appState.selectedArticleIds.removeAll()
                }
            }
        } label: {
            if count == 1 {
                Label(
                    article.isRead ? "Mark as Unread" : "Mark as Read",
                    systemImage: article.isRead ? "envelope.badge" : "envelope.open"
                )
            } else {
                Label("Mark \(count) as Read", systemImage: "envelope.open")
            }
        }

        if count > 1 {
            Button {
                Task {
                    try? await appState.bulkMarkRead(articleIds: effectiveIds, isRead: false)
                    appState.selectedArticleIds.removeAll()
                }
            } label: {
                Label("Mark \(count) as Unread", systemImage: "envelope.badge")
            }
        }

        // Bookmark - only for single article
        if count == 1 {
            Button {
                Task {
                    try? await appState.toggleBookmark(articleId: article.id)
                }
            } label: {
                Label(
                    article.isBookmarked ? "Remove Bookmark" : "Bookmark",
                    systemImage: article.isBookmarked ? "bookmark.slash" : "bookmark"
                )
            }

            // Feature - admin-only on web; macOS app is treated as admin.
            Button {
                appState.beginFeatureFlow(for: article)
            } label: {
                Label(
                    article.isFeatured ? "Edit Featured…" : "Feature…",
                    systemImage: article.isFeatured ? "star.fill" : "star"
                )
            }

            if article.isFeatured {
                Button {
                    Task {
                        try? await appState.unfeatureArticle(articleId: article.id)
                    }
                } label: {
                    Label("Unfeature", systemImage: "star.slash")
                }
            }
        }

        Divider()

        // Copy/Share - only for single article
        if count == 1 {
            Button {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(article.url.absoluteString, forType: .string)
            } label: {
                Label("Copy Link", systemImage: "link")
            }

            ShareLink(item: article.url) {
                Label("Share", systemImage: "square.and.arrow.up")
            }

            Divider()

            // AI actions
            let hasSummary = article.summaryShort != nil
            Button {
                appState.triggerSummarization(articleId: article.id)
            } label: {
                Label(
                    hasSummary ? "Regenerate Summary" : "Summarize",
                    systemImage: hasSummary ? "arrow.clockwise" : FeatureSymbol.summarize
                )
            }

            Button {
                Task {
                    await appState.openArticle(article, tab: .chat)
                }
            } label: {
                Label("Ask About Article", systemImage: "bubble.left.and.bubble.right")
            }

            Button {
                Task {
                    await appState.openArticle(article, tab: .related)
                }
            } label: {
                Label("Find Related Articles", systemImage: "link.circle")
            }

            Button {
                Task {
                    try? await appState.promoteArticleToComposer(articleId: article.id)
                }
            } label: {
                Label("Send to Composer", systemImage: "paperplane")
            }
        }

        // Mark Above/Below as Read
        Divider()

        Button {
            markArticlesAboveAsRead()
        } label: {
            Label("Mark Above as Read", systemImage: "arrow.up.to.line")
        }

        Button {
            markArticlesBelowAsRead()
        } label: {
            Label("Mark Below as Read", systemImage: "arrow.down.to.line")
        }

        // Selection management
        if !isInSelection {
            Divider()

            Button {
                appState.selectedArticleIds.insert(article.id)
            } label: {
                Label("Add to Selection", systemImage: "plus.circle")
            }
        }
    }

    private func markArticlesAboveAsRead() {
        let allArticles = appState.groupedArticles.flatMap { $0.articles }
        guard let currentIndex = allArticles.firstIndex(where: { $0.id == article.id }) else { return }

        let articlesToMark = allArticles[..<currentIndex].filter { !$0.isRead }
        guard !articlesToMark.isEmpty else { return }

        Task {
            try? await appState.bulkMarkRead(articleIds: articlesToMark.map { $0.id }, isRead: true)
        }
    }

    private func markArticlesBelowAsRead() {
        let allArticles = appState.groupedArticles.flatMap { $0.articles }
        guard let currentIndex = allArticles.firstIndex(where: { $0.id == article.id }) else { return }

        let startIndex = allArticles.index(after: currentIndex)
        guard startIndex < allArticles.endIndex else { return }

        let articlesToMark = allArticles[startIndex...].filter { !$0.isRead }
        guard !articlesToMark.isEmpty else { return }

        Task {
            try? await appState.bulkMarkRead(articleIds: articlesToMark.map { $0.id }, isRead: true)
        }
    }

    private func feedName(for feedId: Int) -> String? {
        appState.feeds.first { $0.id == feedId }?.name
    }
}

// #Preview needs Xcode's macro plugin; off by default. See BUILDING.md.
#if PREVIEWS
#Preview {
    let article = Article(
        id: 1,
        feedId: 1,
        url: URL(string: "https://example.com")!,
        sourceUrl: nil,
        title: "OpenAI Announces GPT-5 with Revolutionary Capabilities",
        summaryShort: "OpenAI has unveiled GPT-5, the latest iteration of its large language model with significant improvements in reasoning and multimodal capabilities.",
        isRead: false,
        isBookmarked: true,
        publishedAt: Date().addingTimeInterval(-7200),
        createdAt: Date(),
        readingTimeMinutes: 5,
        author: "John Doe",
        keyPoints: nil,
        relatedLinkCount: 3,
        hasChat: true
    )

    ArticleRow(article: article)
        .environmentObject(AppState())
        .padding()
        .frame(width: 350)
}
#endif
#endif
