#if os(iOS)
import SwiftUI
import DPUI

/// The reader: headline, the summary and key points first, then the article.
struct MobileReaderView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.openURL) private var openURL
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var systemScheme
    @State private var articleHeight: CGFloat = 200
    /// The article a summary is being generated for, if any.
    @State private var summarizingID: Int?
    /// The article whose body the web view has finished loading.
    @State private var loadedBodyID: Int?

    private var theme: ArticleTheme { appState.settings.articleTheme }

    var body: some View {
        Group {
            if let detail = appState.selectedArticleDetail {
                reader(detail)
            } else if appState.selectedArticle != nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView("No Article Selected",
                                       systemImage: "doc.text",
                                       description: Text("Choose an article to read it here."))
            }
        }
        .background(theme.palette.backgroundColor)
        // A theme colors the reading surface, not the bars around it, so the
        // palette's appearance is set for this view's content only.
        .environment(\.colorScheme, theme.palette.colorScheme ?? systemScheme)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func reader(_ detail: ArticleDetail) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.large) {
                header(detail)
                if hasSummary(detail) {
                    summary(detail)
                } else {
                    summaryPrompt(detail)
                }
                if let content = detail.content, !content.isEmpty {
                    MobileHTMLView(html: content,
                                   height: $articleHeight,
                                   fontSize: appState.settings.articleFontSize.bodyFontSize,
                                   lineHeight: appState.settings.articleLineSpacing.multiplier,
                                   fontFamily: appState.settings.contentTypeface.cssFontFamily,
                                   theme: theme,
                                   accessibilityContrast: contrast == .increased,
                                   reduceTransparency: reduceTransparency,
                                   onLoaded: { loadedBodyID = detail.id })
                        .frame(height: articleHeight)
                        .opacity(loadedBodyID == detail.id ? 1 : 0)
                        .overlay(alignment: .top) {
                            if loadedBodyID != detail.id {
                                ProgressView()
                                    .padding(.top, Spacing.large)
                                    .accessibilityLabel("Loading article")
                            }
                        }
                } else {
                    Text("This article has no text yet. Open it in Safari to read it at the source.")
                        .font(.callout)
                        .foregroundStyle(theme.palette.secondaryTextColor)
                }
            }
            .padding(Spacing.large)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .id(detail.id)
        // The headline scrolls under the bar. The default soft edge leaves it
        // legible behind the buttons; a hard edge gives the bar its own
        // surface. (A visible toolbar background has no effect on iOS 26.)
        .scrollEdgeEffectStyle(.hard, for: .top)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    appState.performAction { try await appState.toggleBookmark(articleId: detail.id) }
                } label: {
                    Label(detail.isBookmarked ? "Remove from Saved" : "Save",
                          systemImage: detail.isBookmarked ? "bookmark.fill" : "bookmark")
                }
                ShareLink(item: detail.originalUrl, subject: Text(detail.displayTitle)) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                Menu {
                    Button {
                        appState.performAction {
                            try await appState.markRead(articleId: detail.id, isRead: !detail.isRead)
                        }
                    } label: {
                        Label(detail.isRead ? "Mark as Unread" : "Mark as Read",
                              systemImage: detail.isRead ? "circle.fill" : "circle")
                    }
                    Button {
                        summarize(detail.id)
                    } label: {
                        Label(hasSummary(detail) ? "Summarize Again" : "Generate Summary",
                              systemImage: "text.alignleft")
                    }
                    .disabled(summarizingID != nil)
                    if let article = appState.selectedArticle, article.id == detail.id {
                        MobileFeatureButton(article: article)
                    }
                    Divider()
                    Button {
                        openURL(detail.originalUrl)
                    } label: {
                        Label("Open in Safari", systemImage: "safari")
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
        }
    }

    private func hasSummary(_ detail: ArticleDetail) -> Bool {
        detail.summaryFull != nil || detail.summaryShort != nil || !(detail.keyPoints ?? []).isEmpty
    }

    private func summarize(_ id: Int) {
        guard summarizingID == nil else { return }
        summarizingID = id
        Task {
            defer { summarizingID = nil }
            do {
                try await appState.summarizeArticle(articleId: id)
            } catch {
                if !error.isCancellation {
                    appState.error = error.localizedDescription
                }
            }
        }
    }

    /// Shown in the summary's place when an article has none yet.
    private func summaryPrompt(_ detail: ArticleDetail) -> some View {
        HStack(spacing: Spacing.medium) {
            if summarizingID == detail.id {
                ProgressView()
                Text("Generating summary…")
            } else {
                Button("Generate Summary") { summarize(detail.id) }
                    .disabled(summarizingID != nil)
            }
            Spacer(minLength: 0)
        }
        .font(.callout)
        .foregroundStyle(theme.palette.textColor)
        .padding(Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.palette.chromeBackground, in: RoundedRectangle(cornerRadius: 12))
    }

    private func header(_ detail: ArticleDetail) -> some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text(detail.displayTitle)
                .font(.title2.bold())
                .foregroundStyle(theme.palette.textColor)
                .accessibilityAddTraits(.isHeader)
            Text(byline(detail))
                .font(.subheadline)
                .foregroundStyle(theme.palette.secondaryTextColor)
            // Authors get their own line: a long list is cut short without
            // hiding the source, age and reading time above it.
            if let author = detail.author, !author.isEmpty {
                Text(author)
                    .font(.subheadline)
                    .lineLimit(2)
                    .foregroundStyle(theme.palette.secondaryTextColor)
            }
            if detail.isFeatured {
                Label(detail.featuredNote ?? "Featured", systemImage: "star.fill")
                    .font(.subheadline)
                    .foregroundStyle(theme.palette.secondaryTextColor)
                    .accessibilityLabel(detail.featuredNote.map { "Featured. \($0)" } ?? "Featured")
            }
        }
    }

    private func byline(_ detail: ArticleDetail) -> String {
        let source = appState.feeds.first { $0.id == detail.feedId }?.name ?? detail.siteName
        return [source, detail.timeAgo, detail.estimatedReadTime]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private func summary(_ detail: ArticleDetail) -> some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack(spacing: Spacing.small) {
                Text("Summary")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text("Generated")
                    .font(.caption)
                    .foregroundStyle(theme.palette.secondaryTextColor)
            }
            if let text = detail.summaryFull ?? detail.summaryShort {
                Text(text)
                    .font(.body)
            }
            if let points = detail.keyPoints, !points.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    ForEach(points, id: \.self) { point in
                        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                            Text("•").accessibilityHidden(true)
                            Text(point)
                        }
                    }
                }
                .font(.callout)
            }
        }
        .foregroundStyle(theme.palette.textColor)
        .padding(Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.palette.chromeBackground, in: RoundedRectangle(cornerRadius: 12))
    }
}
#endif
