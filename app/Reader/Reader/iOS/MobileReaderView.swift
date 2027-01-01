#if os(iOS)
import SwiftUI
import DPUI

/// The reader: headline, the summary and key points first, then the article.
struct MobileReaderView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var systemScheme
    /// The article a summary is being generated for, if any.
    @State private var summarizingID: Int?
    @State private var showAsk = false
    /// The article whose text is being extracted, if any.
    @State private var extractingID: Int?
    @State private var showLogin = false
    @State private var reading = ArticleReading()

    private var theme: ArticleTheme { appState.settings.articleTheme }

    var body: some View {
        Group {
            if let detail = appState.selectedArticleDetail {
                reader(detail)
            } else if appState.selectedArticle != nil, appState.selectedArticleUnavailableOffline {
                ContentUnavailableView("Not Saved for Offline",
                                       systemImage: "wifi.slash",
                                       description: Text("This article wasn't saved before you went offline. It will open when you're connected."))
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
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.large) {
                header(detail)
                if hasSummary(detail) {
                    MobileSummaryCard(short: detail.summaryShort,
                                      text: detail.summaryFull ?? detail.summaryShort,
                                      keyPoints: detail.keyPoints ?? [],
                                      readTime: detail.estimatedReadTime,
                                      theme: theme,
                                      // Without this the reader is left far
                                      // down the article, on a part of the
                                      // page the web view has not drawn yet.
                                      onCollapse: { withAnimation { proxy.scrollTo("summary", anchor: .top) } })
                        .id("summary")
                } else {
                    MobileSummaryPrompt(isWorking: summarizingID == detail.id,
                                        isDisabled: summarizingID != nil,
                                        theme: theme) { summarize(detail.id) }
                }
                if let content = detail.content, !content.isEmpty {
                    // The title is already above, so the article's own copy goes.
                    MobileArticleBody(itemID: "feed-\(detail.id)",
                                      html: ReaderHTML.removingRepeatedTitle(from: content, title: detail.displayTitle),
                                      scrollProxy: proxy, reading: $reading)
                } else if extractingID == detail.id {
                    ProgressView("Extracting article…")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Spacing.large)
                } else {
                    VStack(alignment: .leading, spacing: Spacing.medium) {
                        Text("This article has no text yet. Extract it to read it here.")
                            .font(.callout)
                            .foregroundStyle(theme.palette.secondaryTextColor)
                        Button("Extract Article") { extract(detail) }
                            .buttonStyle(.bordered)
                    }
                }
            }
            .padding(Spacing.large)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .overlay(alignment: .top) { MobileReadingStrip(reading: reading, theme: theme) }
        .overlay(alignment: .bottom) {
            // An article that already has text stays readable while a new
            // copy is fetched, so the progress sits over it.
            if extractingID == detail.id, !(detail.content ?? "").isEmpty {
                Label {
                    Text("Extracting article…")
                } icon: {
                    ProgressView()
                }
                .font(.footnote)
                .padding(.horizontal, Spacing.large)
                .padding(.vertical, Spacing.small)
                .background(.regularMaterial, in: Capsule())
                .padding(.bottom, Spacing.large)
                .accessibilityElement(children: .combine)
            }
        }
        }
        .id(detail.id)
        // The headline scrolls under the bar. The default soft edge leaves it
        // legible behind the buttons; a hard edge gives the bar its own
        // surface. (A visible toolbar background has no effect on iOS 26.)
        .scrollEdgeEffectStyle(.hard, for: .top)
        .sheet(isPresented: $showAsk) {
            MobileAskView(articleID: detail.id, title: detail.displayTitle)
        }
        .sheet(isPresented: $showLogin) {
            // Signing in is for reading this article, so Done extracts it
            // with the new session, as the Mac does.
            MobileSiteLoginView(initialURL: detail.originalUrl) {
                extract(detail, withSession: true)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    appState.performAction { try await appState.toggleBookmark(articleId: detail.id) }
                } label: {
                    Label(detail.isBookmarked ? "Remove from Saved" : "Save",
                          systemImage: detail.isBookmarked ? "bookmark.fill" : "bookmark")
                }
                Button {
                    showAsk = true
                } label: {
                    Label("Ask", systemImage: FeatureSymbol.ask)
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
                    Section {
                        Button {
                            extract(detail)
                        } label: {
                            Label("Extract Article", systemImage: "arrow.down.doc")
                        }
                        Button {
                            extract(detail, withSession: true)
                        } label: {
                            Label("Extract with App Session", systemImage: "key")
                        }
                        Button {
                            showLogin = true
                        } label: {
                            Label("Log in to Site…", systemImage: "person.badge.key")
                        }
                    }
                    .disabled(extractingID != nil)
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

    /// Fetches the article's full text. With `withSession`, the page is
    /// loaded on this device with the sites' sign-ins from Log in to Site,
    /// then sent to the backend to extract; otherwise the backend fetches it.
    private func extract(_ detail: ArticleDetail, withSession: Bool = false) {
        guard extractingID == nil else { return }
        let id = detail.id
        extractingID = id
        Task {
            defer { extractingID = nil }
            do {
                if withSession {
                    try await appState.fetchArticleContentAuthenticated(articleId: id, url: detail.originalUrl)
                } else {
                    try await appState.fetchArticleContent(articleId: id)
                }
                // Replaces the copy saved for offline with the new text.
                _ = try? await appState.apiClient.getArticle(id: id)
            } catch {
                if error.isOffline {
                    appState.error = "You're offline. Extract the article when you're connected."
                } else if !error.isCancellation {
                    appState.error = error.localizedDescription
                }
            }
        }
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

    private func header(_ detail: ArticleDetail) -> some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text(detail.displayTitle)
                .modifier(MobileTitleFont(theme: appState.settings.headlineTheme))
                .foregroundStyle(theme.palette.textColor)
                .accessibilityAddTraits(.isHeader)
            Text(byline(detail))
                .font(.subheadline)
                .foregroundStyle(theme.palette.secondaryTextColor)
            // Authors get their own line: a long list is cut short without
            // hiding the source, age and reading time above it.
            // Some feeds give the site's domain as the author; that says nothing.
            if let author = detail.author, !author.isEmpty, detail.url.host()?.hasSuffix(author.lowercased()) != true {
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
}
#endif
