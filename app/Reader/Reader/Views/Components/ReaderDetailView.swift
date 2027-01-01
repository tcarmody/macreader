#if os(macOS)
import SwiftUI
import DPUI

/// Shared reader; origin changes capabilities, never the reading layout.
struct ReaderDetailView: View {
    let item: ReaderItem
    @ObservedObject var scrollState: ArticleScrollState
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var colorScheme
    @State private var activeTab: DetailTab = .article
    @State private var contentHeight: CGFloat = 200
    @State private var isSummarizing = false
    @State private var isFetching = false
    @State private var isPromoting = false
    @State private var isFindingRelated = false
    @State private var operationError: String?
    @State private var hasChat = false
    @State private var showLogin = false
    @State private var showDelete = false
    @State private var summaryTask: Task<Void, Never>?
    @State private var scrollOffsets: [DetailTab: CGFloat] = [:]
    /// Where the reader is in the article, for the status bar.
    @State private var reading = ArticleReading()
    /// The inspector's section, remembered per window.
    @SceneStorage("reader.inspectorTab") private var inspectorTab: DetailTab = .ai

    private var fontSize: ArticleFontSize {
        appState.readerModeEnabled ? appState.settings.readerModeFontSize : appState.settings.articleFontSize
    }
    private var lineSpacing: ArticleLineSpacing {
        appState.readerModeEnabled ? appState.settings.readerModeLineSpacing : appState.settings.articleLineSpacing
    }
    private var theme: ArticleTheme { appState.settings.articleTheme }
    private var contentLength: Int { item.content?.utf8.count ?? 0 }

    var body: some View {
        VStack(spacing: 0) {
            // The section tabs and the inspector show the same three
            // sections, so only one of them is ever on screen: with the
            // inspector open, the main pane is the article alone.
            if !appState.inspectorVisible {
            Picker("Reader section", selection: $activeTab) {
                ForEach(DetailTab.allCases, id: \.self) { tab in Text(tab.title).tag(tab) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .themedSurface(.chrome, theme: theme)
            .accessibilityLabel("Reader sections")
            .accessibilityHint("Choose Content, Summary, Related, or Ask")
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        Color.clear.frame(height: 0).id(ArticleScrollState.topAnchorID)
                        ReaderHeader(item: item, fontSize: fontSize)
                        if let operationError {
                            Label(operationError, systemImage: "exclamationmark.triangle")
                                .font(.callout)
                                .textSelection(.enabled)
                                .foregroundStyle(.red)
                                .accessibilityAddTraits(.isStaticText)
                        }
                        tabContent
                        if showsActionFooter { actionFooter }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                    .frame(maxWidth: 760, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .background(ScrollViewAccessor(scrollState: scrollState))
                }
                .background(theme.backgroundColor)
                .foregroundStyle(theme.textColor)
                .tint(theme.accentColor)
                .environment(\.colorScheme, theme.preferredColorScheme ?? colorScheme)
                .onAppear { scrollState.scrollProxy = proxy }
            }
            statusBar
        }
        .inspector(isPresented: $appState.inspectorVisible) {
            inspector.inspectorColumnWidth(min: 260, ideal: 320, max: 480)
        }
        .toolbar(id: "reader-toolbar") { readerToolbar.customizationBehavior(.reorderable) }
        .toolbarRole(.editor)
        .onChange(of: appState.inspectorVisible) { _, isVisible in
            guard isVisible, activeTab != .article else { return }
            if DetailTab.inspectorTabs.contains(activeTab) { inspectorTab = activeTab }
            activeTab = .article
        }
        .onChange(of: activeTab) { oldTab, newTab in
            scrollOffsets[oldTab] = scrollState.offset
            ReaderPositionStore.shared.save(itemID: item.id, contentLength: contentLength,
                                            tab: newTab, offsets: scrollOffsets)
            scrollState.restoreOffset(scrollOffsets[newTab] ?? 0)
            announce("Showing \(newTab.title)")
        }
        .onChange(of: contentHeight) { _, _ in
            if activeTab == .article { scrollState.finishRestoringOffset() }
        }
        .onChange(of: appState.pendingDetailTab) { _, _ in consumePendingTab() }
        .onChange(of: appState.pendingReaderCommand) { _, command in
            guard let command else { return }
            appState.pendingReaderCommand = nil
            perform(command)
        }
        .onAppear {
            if let saved = ReaderPositionStore.shared.restore(itemID: item.id, contentLength: contentLength) {
                activeTab = saved.0
                scrollOffsets = saved.1
                scrollState.restoreOffset(scrollOffsets[activeTab] ?? 0)
            }
            consumePendingTab()
        }
        .onDisappear {
            scrollOffsets[activeTab] = scrollState.offset
            ReaderPositionStore.shared.save(itemID: item.id, contentLength: contentLength,
                                            tab: activeTab, offsets: scrollOffsets)
            summaryTask?.cancel()
            scrollState.stopObservingScroll()
        }
        .sheet(isPresented: $showLogin) {
            if let url = item.url {
                SiteLoginView(initialURL: url, siteTitle: item.source) { fetchContent(authenticated: true) }
            }
        }
        .alert("Delete from Library?", isPresented: $showDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                Task {
                    do { try await appState.deleteLibraryItem(itemId: item.itemID) }
                    catch { appState.error = error.localizedDescription }
                }
            }
        } message: { Text("This deletes “\(item.title)” and its saved content.") }
    }

    /// Summary, Related or Ask beside the article (BLUESKY.md, "An inspector").
    /// A second place to see them, not a replacement: the reader's own
    /// sections stay. It is window furniture, so it keeps the system look
    /// and takes no article theme.
    private var inspector: some View {
        VStack(spacing: 0) {
            Picker("Inspector section", selection: $inspectorTab) {
                ForEach(DetailTab.inspectorTabs, id: \.self) { tab in Text(tab.title).tag(tab) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .accessibilityLabel("Inspector section")
            Divider()
            ScrollView {
                content(for: DetailTab.inspectorTabs.contains(inspectorTab) ? inspectorTab : .ai)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Inspector")
    }

    @ViewBuilder private var tabContent: some View { content(for: activeTab) }

    @ViewBuilder private func content(for tab: DetailTab) -> some View {
        switch tab {
        case .article:
            if let content = item.content, !content.isEmpty {
                if item.hasGlance {
                    ReaderGlancePanel(item: item, fontSize: fontSize, lineSpacing: lineSpacing,
                                      showsSummaryLink: !appState.inspectorVisible,
                                      onShowSummary: { activeTab = .ai })
                }
                OutlinedArticle(html: item.renderedContent,
                                scrollTo: { id in scrollState.scrollProxy?.scrollTo(id, anchor: .top) },
                                textColor: theme.textColor, secondaryColor: theme.secondaryTextColor,
                                // Nothing covers the top of the Mac reader, so a heading
                                // counts as reached only when it is close to the top.
                                topAllowance: 48,
                                reading: $reading) { html, onHeadingTops in
                HTMLContentView(html: html, dynamicHeight: $contentHeight,
                    fontSize: fontSize.bodyFontSize * appState.settings.articleTextScale,
                    lineHeight: lineSpacing.multiplier,
                    fontFamily: appState.settings.articleTextCSSFontFamily,
                    headlineTheme: appState.settings.headlineTheme, theme: theme,
                    accessibilityContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast,
                    reduceTransparency: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency,
                    onSelectionChange: { text in
                        if appState.readerSelection != text { appState.readerSelection = text }
                    },
                    onQuote: { perform(.quote) },
                    onHeadingTops: onHeadingTops,
                    quoteSource: ComposerQuoteLink.Source(title: item.title, url: item.url))
                    .frame(height: contentHeight)
                }
            } else {
                ContentUnavailableView {
                    Label("No Content Available", systemImage: "doc.text")
                } description: {
                    Text(item.origin == .feed ? "Extract the article to read it here." : "This item has no extracted text.")
                } actions: {
                    // Paywalled sites are exactly where plain extraction
                    // fails, so offer the session-backed paths here rather
                    // than making the user find them in a toolbar menu.
                    if item.origin == .feed {
                        actionButton(.extractArticle, showsIcon: false)
                        actionButton(.extractWithSession, showsIcon: false)
                        actionButton(.logInToSite, showsIcon: false)
                    }
                }
            }
        case .ai:
            // The way back from the At a glance panel's "Full Summary" link.
            // Not in the inspector, where the article is already beside it.
            if activeTab == .ai, !appState.inspectorVisible, !(item.content?.isEmpty ?? true) {
                Button("Back to Article") { activeTab = .article }
                    .buttonStyle(.link)
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ReaderSummarySection(item: item, fontSize: fontSize, lineSpacing: lineSpacing,
                                 isSummarizing: isSummarizing, onGenerate: summarize)
        case .related:
            ArticleRelatedLinksSection(relatedLinks: item.relatedLinks, fontSize: fontSize,
                lineSpacing: lineSpacing, appTypeface: appState.settings.effectiveAppTypeface,
                isLoadingRelated: isFindingRelated, relatedLinksError: item.relatedLinksError,
                onFindRelated: findRelated)
        case .chat:
            if item.summaryFull != nil {
                ArticleChatSection(articleId: item.itemID, headerLabel: "Ask", fontSize: fontSize,
                    lineSpacing: lineSpacing, appTypeface: appState.settings.effectiveAppTypeface,
                    isExpanded: .constant(true), hasChat: $hasChat)
            } else {
                ContentUnavailableView {
                    Label("Start with a Summary", systemImage: "bubble.left.and.bubble.right")
                } description: { Text("Generate a summary to discuss this item.") }
                actions: { Button("Generate Summary") { summarize() }.disabled(isSummarizing) }
            }
        }
    }

    /// Only under the article itself, and only when there's something to have
    /// read — the empty state already offers the extraction actions inline,
    /// and repeating them under a "No Content Available" placeholder would
    /// just be the same three buttons twice.
    private var showsActionFooter: Bool {
        activeTab == .article && !(item.content?.isEmpty ?? true)
    }

    /// End-of-article actions. These are also in the toolbar and the Reader
    /// menu; this surface exists because finishing the article is when most
    /// of them actually get used, and the cursor is already down here.
    ///
    /// Deliberately *not* a floating control strip — it sits after the text,
    /// scrolls with it, and is separated by a rule, so it reads as the end of
    /// the document rather than the in-content button bar MACUX.md rules out.
    private var actionFooter: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            Text("Actions")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 8, alignment: .leading)],
                      alignment: .leading, spacing: 8) {
                ForEach(ReaderAction.sections(for: item).flatMap { $0 }) { action in
                    Button(action.title(for: item), systemImage: action.systemImage,
                           role: action.role) { perform(action.command) }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .disabled(!action.isEnabled(for: item, activity: activity))
                }
            }
        }
        .padding(.top, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Article actions")
    }

    private var statusBar: some View {
        HStack(spacing: 12) {
            if isSummarizing || isFetching || isPromoting || isFindingRelated {
                ProgressView().controlSize(.small)
                Text(isSummarizing ? "Generating summary…" : isFetching ? "Extracting content…" : isPromoting ? "Sending to Composer…" : "Finding related articles…")
            } else {
                if let readTime = item.readTime { Text(readTime) }
                if item.summaryFull != nil { Label("Summarized", systemImage: FeatureSymbol.summarize) }
            }
            if activeTab == .article, let section = reading.section {
                Text(section).truncationMode(.tail).layoutPriority(-1)
            }
            Spacer(minLength: 4)
            Text("\(Int(scrollState.scrollProgress * 100))%")
                .monospacedDigit()
                .accessibilityLabel("Reading progress, \(Int(scrollState.scrollProgress * 100)) percent")
            Text(item.isRead ? "Read" : "Unread")
        }
        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .themedSurface(.chrome, theme: theme)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(statusAccessibilityLabel)
    }

    private var statusAccessibilityLabel: String {
        let progress = Int(scrollState.scrollProgress * 100)
        if isSummarizing { return "Generating summary. Reading progress, \(progress) percent." }
        if isFetching { return "Extracting content. Reading progress, \(progress) percent." }
        if isPromoting { return "Sending to Composer. Reading progress, \(progress) percent." }
        if isFindingRelated { return "Finding related articles. Reading progress, \(progress) percent." }
        let readState = item.isRead ? "Read" : "Unread"
        return "Reading progress, \(progress) percent. \(readState)."
    }

    @ToolbarContentBuilder private var readerToolbar: some CustomizableToolbarContent {
        ToolbarItem(id: "reader-mode", placement: .navigation, showsByDefault: true) {
            Button { appState.readerModeEnabled.toggle() } label: {
                Label("Reader Mode", systemImage: appState.readerModeEnabled ? "book.fill" : "book")
            }
            .helpLabel(appState.readerModeEnabled ? "Exit Reader Mode (f)" : "Enter Reader Mode (f)")
            .accessibilityHint(appState.readerModeEnabled ? "Uses the reader typography settings" : "Uses the reader typography settings")
        }
        ToolbarItem(id: "mark-read", placement: .primaryAction, showsByDefault: false) {
            Button { updateRead() } label: {
                Label(item.isRead ? "Mark as Unread" : "Mark as Read", systemImage: item.isRead ? "envelope.badge" : "envelope.open")
            }.helpLabel(item.isRead ? "Mark as Unread" : "Mark as Read")
        }
        ToolbarItem(id: "bookmark", placement: .primaryAction, showsByDefault: false) {
            Button { toggleBookmark() } label: {
                Label(item.isBookmarked ? "Remove Bookmark" : "Bookmark", systemImage: item.isBookmarked ? "bookmark.fill" : "bookmark")
            }.helpLabel(item.isBookmarked ? "Remove Bookmark" : "Bookmark")
        }
        // The reader's verbs, from the same registry as the Reader menu.
        ToolbarItem(id: "summarize", placement: .primaryAction, showsByDefault: true) {
            toolbarButton(.summarize)
        }
        ToolbarItem(id: "quote", placement: .primaryAction, showsByDefault: true) {
            toolbarButton(.quoteToDraft)
        }
        ToolbarItem(id: "send-to-composer", placement: .primaryAction, showsByDefault: false) {
            toolbarButton(.sendToComposer)
        }
        ToolbarItem(id: "share", placement: .primaryAction, showsByDefault: true) {
            Menu {
                if let url = item.url { ShareLink(item: url) { Label("Share Link", systemImage: "link") } }
                ShareLink(item: item.shareText) { Label("Share with Summary", systemImage: "text.quote") }
                    .disabled(item.summaryFull == nil && item.summaryShort == nil)
                Button("Copy Summary") {
                    copy([item.summaryFull ?? item.summaryShort, item.source, item.url?.absoluteString].compactMap { $0 }.joined(separator: "\n\n"))
                }.disabled(item.summaryFull == nil && item.summaryShort == nil)
                if let url = item.url { Button("Copy Link") { copy(url.absoluteString) } }
            } label: { Label("Share", systemImage: "square.and.arrow.up") }
                .helpLabel("Share")
        }
        ToolbarItem(id: "inspector", placement: .primaryAction, showsByDefault: true) {
            Button { appState.inspectorVisible.toggle() } label: {
                Label(appState.inspectorVisible ? "Hide Inspector" : "Show Inspector", systemImage: "sidebar.right")
            }
            .helpLabel(appState.inspectorVisible ? "Hide Inspector (⌥⌘I)" : "Show Inspector (⌥⌘I)")
        }
        ToolbarItem(id: "more-actions", placement: .primaryAction, showsByDefault: true) {
            Menu {
                if let url = item.url {
                    Button("Open in Browser", systemImage: "safari") { NSWorkspace.shared.open(url) }
                }
                overflowActions
            } label: { Label("More Actions", systemImage: "ellipsis.circle") }
                .helpLabel("More Actions")
        }
    }

    /// The overflow menu's action list, grouped into divider-separated runs.
    /// Unavailable actions are omitted here — extraction is meaningless for a
    /// local PDF — while the menu bar shows them disabled instead.
    @ViewBuilder private var overflowActions: some View {
        let sections = ReaderAction.sections(for: item)
        ForEach(Array(sections.enumerated()), id: \.offset) { index, actions in
            // Only divide from something that precedes it.
            if index > 0 || item.url != nil { Divider() }
            ForEach(actions) { actionButton($0) }
        }
    }

    @ViewBuilder private func actionButton(_ action: ReaderAction, showsIcon: Bool = true) -> some View {
        let title = action.title(for: item)
        let run = { perform(action.command) }
        Group {
            if showsIcon {
                Button(title, systemImage: action.systemImage, role: action.role, action: run)
            } else {
                Button(title, role: action.role, action: run)
            }
        }
        .disabled(!action.isEnabled(for: item, activity: activity))
    }

    private func toolbarButton(_ action: ReaderAction) -> some View {
        let title = action.title(for: item)
        return Button { perform(action.command) } label: {
            Label(title, systemImage: action.systemImage)
        }
        .disabled(!action.isEnabled(for: item, activity: activity))
        .helpLabel(title)
    }

    private var activity: ReaderActivity {
        ReaderActivity(isFetching: isFetching, isSummarizing: isSummarizing,
                       isFindingRelated: isFindingRelated, isPromoting: isPromoting,
                       hasSelection: activeTab == .article && !appState.readerSelection.isEmpty)
    }

    private func perform(_ command: ReaderCommand) {
        switch command {
        case .extract: fetchContent()
        case .extractAuthenticated: fetchContent(authenticated: true)
        case .login: showLogin = true
        case .summarize: summarize()
        case .findRelated:
            if appState.inspectorVisible { inspectorTab = .related } else { activeTab = .related }
            findRelated()
        case .quote: quote()
        case .promote: promote()
        case .delete: showDelete = true
        }
    }

    private func consumePendingTab() {
        guard let tab = appState.pendingDetailTab else { return }
        appState.pendingDetailTab = nil
        if appState.inspectorVisible && DetailTab.inspectorTabs.contains(tab) { inspectorTab = tab } else { activeTab = tab }
        if tab == .ai && item.summaryFull == nil { summarize() }
        if tab == .related && item.relatedLinks.isEmpty { findRelated() }
    }

    private func announce(_ message: String) {
        NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested, userInfo: [
            .announcement: message,
            .priority: 90
        ])
    }
    private func updateRead() {
        Task {
            do {
                if item.origin == .library { try await appState.markLibraryItemRead(itemId: item.itemID, isRead: !item.isRead) }
                else { try await appState.markRead(articleId: item.itemID, isRead: !item.isRead) }
            } catch { appState.error = error.localizedDescription }
        }
    }
    private func toggleBookmark() {
        Task {
            do {
                if item.origin == .library { try await appState.toggleLibraryItemBookmark(itemId: item.itemID) }
                else { try await appState.toggleBookmark(articleId: item.itemID) }
            } catch { appState.error = error.localizedDescription }
        }
    }
    private func summarize() {
        guard !isSummarizing else { return }
        // With the inspector showing the summary, the article stays put.
        if !(appState.inspectorVisible && inspectorTab == .ai) { activeTab = .ai }
        isSummarizing = true
        operationError = nil
        summaryTask = Task {
            defer { isSummarizing = false }
            do {
                if item.origin == .library { try await appState.summarizeLibraryItem(itemId: item.itemID) }
                else { try await appState.summarizeArticle(articleId: item.itemID) }
            } catch { if !error.isCancellation { operationError = error.localizedDescription } }
        }
    }
    private func findRelated() {
        guard !isFindingRelated else { return }
        isFindingRelated = true
        Task {
            defer { isFindingRelated = false }
            if item.origin == .library { await appState.loadRelatedLinksForLibraryItem(itemId: item.itemID) }
            else { await appState.loadRelatedLinks(for: item.itemID) }
        }
    }
    private func fetchContent(authenticated: Bool = false) {
        guard !isFetching, let url = item.url, item.origin == .feed else { return }
        isFetching = true
        operationError = nil
        Task {
            defer { isFetching = false }
            do {
                if authenticated { try await appState.fetchArticleContentAuthenticated(articleId: item.itemID, url: url) }
                else { try await appState.fetchArticleContent(articleId: item.itemID) }
            } catch { operationError = error.localizedDescription }
        }
    }
    private func promote() {
        isPromoting = true
        operationError = nil
        Task {
            defer { isPromoting = false }
            do {
                if item.origin == .library { try await appState.promoteLibraryItemToComposer(itemId: item.itemID) }
                else { try await appState.promoteArticleToComposer(articleId: item.itemID) }
            } catch { operationError = error.localizedDescription }
        }
    }
    private func quote() {
        let selection = appState.readerSelection
        guard activeTab == .article, !selection.isEmpty else { return }
        operationError = nil
        Task {
            do { try await appState.quoteToDraft(item: item, selection: selection) }
            catch { operationError = error.localizedDescription }
        }
    }
    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

private struct ReaderHeader: View {
    let item: ReaderItem
    let fontSize: ArticleFontSize
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // The source as a kicker over the headline.
            Text(item.source.uppercased())
                .font(.caption.weight(.semibold)).tracking(0.8)
                .foregroundStyle(appState.settings.articleTheme.accentColor)
                .accessibilityLabel(item.source)
            Text(item.title)
                .font(appState.settings.headlineTheme?.headlineFont(size: fontSize.titleFontSize)
                      ?? appState.settings.appTypeface.font(size: fontSize.titleFontSize, weight: .bold))
                .textSelection(.enabled).accessibilityAddTraits(.isHeader)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { metadata }
                VStack(alignment: .leading, spacing: 4) { metadata }
            }
            .font(.caption).foregroundStyle(appState.settings.articleTheme.secondaryTextColor)
            if item.isFeatured, let note = item.featuredNote, !note.isEmpty {
                Text(note.autoLinked()).font(.callout).textSelection(.enabled)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    @ViewBuilder private var metadata: some View {
        Text(item.date, format: .dateTime.month(.abbreviated).day().year())
        if let readTime = item.readTime { Text(readTime) }
        if item.isFeatured { Label("Featured", systemImage: "star.fill") }
        if item.isBookmarked { Label("Bookmarked", systemImage: "bookmark.fill") }
    }
}

/// "At a glance": the generated one-line summary and the first key points,
/// opening the article. A quiet panel, not a card with actions; the full
/// summary stays in its own section.
private struct ReaderGlancePanel: View {
    let item: ReaderItem
    let fontSize: ArticleFontSize
    let lineSpacing: ArticleLineSpacing
    let showsSummaryLink: Bool
    let onShowSummary: () -> Void
    @EnvironmentObject private var appState: AppState

    private var theme: ArticleTheme { appState.settings.articleTheme }
    private var face: AppTypeface { appState.settings.effectiveAppTypeface }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("AT A GLANCE")
                    .font(.caption.weight(.semibold)).tracking(0.8)
                    .accessibilityLabel("At a glance")
                    .accessibilityAddTraits(.isHeader)
                Text("Generated")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryTextColor)
                Spacer(minLength: 8)
                if let readTime = item.readTime {
                    Text(readTime).font(.caption).foregroundStyle(theme.secondaryTextColor)
                }
            }
            if let line = item.summaryShort, !line.isEmpty {
                Text(line.smartQuotes)
                    .font(face.font(size: fontSize.bodyFontSize, weight: .medium))
                    .lineSpacing(fontSize.bodyFontSize * 0.25)
                    .textSelection(.enabled)
            }
            ForEach(item.glancePoints, id: \.self) { point in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\u{2022}").foregroundStyle(theme.secondaryTextColor).accessibilityHidden(true)
                    Text(point.smartQuotes)
                        .font(face.font(size: fontSize.bodyFontSize - 1))
                        .lineSpacing((fontSize.bodyFontSize - 1) * 0.2)
                        .textSelection(.enabled)
                }
            }
            if showsSummaryLink, item.summaryFull != nil || item.keyPoints.count > item.glancePoints.count {
                Button("Full Summary", action: onShowSummary)
                    .buttonStyle(.link)
                    .font(.callout)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(theme.chromeBackground, in: RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .leading) {
            // An accent rule down the leading edge; the heading says what
            // the panel is, so the color carries no meaning of its own.
            UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 8)
                .fill(theme.accentColor)
                .frame(width: 3)
                .accessibilityHidden(true)
        }
    }
}

private struct ReaderSummarySection: View {
    let item: ReaderItem
    let fontSize: ArticleFontSize
    let lineSpacing: ArticleLineSpacing
    let isSummarizing: Bool
    let onGenerate: () -> Void
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if isSummarizing { ProgressView("Generating summary…") }
            if let summary = item.summaryFull ?? item.summaryShort {
                Text(summary.smartQuotes)
                    .font(appState.settings.effectiveAppTypeface.font(size: fontSize.bodyFontSize))
                    .lineSpacing(fontSize.bodyFontSize * (lineSpacing.multiplier - 1))
                    .textSelection(.enabled)
            }
            if item.summaryFull == nil && !isSummarizing {
                Button("Generate Summary", systemImage: FeatureSymbol.summarize, action: onGenerate).buttonStyle(.bordered)
            }
            if !item.keyPoints.isEmpty {
                ReaderKeyPointsSection(keyPoints: item.keyPoints, fontSize: fontSize,
                    lineSpacing: lineSpacing, appTypeface: appState.settings.effectiveAppTypeface)
            }
            if let url = item.url { Link(item.source, destination: url).font(.callout) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ReaderKeyPointsSection: View {
    let keyPoints: [String]
    let fontSize: ArticleFontSize
    let lineSpacing: ArticleLineSpacing
    let appTypeface: AppTypeface

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Key Points")
                .font(appTypeface.font(size: fontSize.bodyFontSize + 2, weight: .semibold))
            ForEach(keyPoints, id: \.self) { point in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "circle.fill").font(.system(size: 5)).padding(.top, 7)
                    Text(point.smartQuotes)
                        .font(appTypeface.font(size: fontSize.bodyFontSize))
                        .lineSpacing(fontSize.bodyFontSize * (lineSpacing.multiplier - 1))
                        .textSelection(.enabled)
                }
            }
        }
    }
}
#endif
