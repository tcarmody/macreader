#if os(iOS)
import SwiftUI
import DPUI

/// The Library: links and documents saved privately. Browse, read, add a
/// link, mark read, save, and delete. Uploading files comes later.
struct MobileLibraryListView: View {
    @EnvironmentObject private var appState: AppState
    @Binding var selectedItemID: LibraryItem.ID?
    @State private var showAddLink = false
    @State private var pendingDelete: LibraryItem?
    /// The query the list on screen was loaded for.
    @State private var lastSearched = ""

    var body: some View {
        List(selection: $selectedItemID) {
            ForEach(appState.visibleLibraryItems) { item in
                MobileLibraryRow(item: item, density: appState.settings.listDensity,
                                 headlineTheme: appState.settings.headlineTheme)
                    .tag(item.id)
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button {
                            appState.performAction {
                                try await appState.markLibraryItemRead(itemId: item.id, isRead: !item.isRead)
                            }
                        } label: {
                            Label(item.isRead ? "Mark as Unread" : "Mark as Read",
                                  systemImage: item.isRead ? "circle.fill" : "circle")
                        }
                        .tint(.accentColor)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button {
                            pendingDelete = item
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .tint(.red)
                        Button {
                            appState.performAction { try await appState.toggleLibraryItemBookmark(itemId: item.id) }
                        } label: {
                            Label(item.isBookmarked ? "Remove from Saved" : "Save",
                                  systemImage: item.isBookmarked ? "bookmark.slash" : "bookmark")
                        }
                        .tint(.orange)
                    }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Library")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if appState.visibleLibraryItems.isEmpty {
                if appState.isLoadingLibrary {
                    ProgressView()
                } else {
                    ContentUnavailableView("Nothing in the Library",
                                           systemImage: "books.vertical",
                                           description: Text("Add a link to read and summarize it here."))
                }
            }
        }
        .refreshable { await appState.loadLibraryItems() }
        // The Library needs a search field of its own: without one, the
        // article list loses its field after a visit here.
        .searchable(text: $appState.searchQuery, prompt: "Search the Library")
        .autocorrectionDisabled()
        .task(id: appState.searchQuery) {
            guard appState.searchQuery != lastSearched else { return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            lastSearched = appState.searchQuery
            await appState.loadLibraryItems()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAddLink = true
                } label: {
                    Label("Add Link", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showAddLink) {
            MobileAddLinkSheet { id in selectedItemID = id }
        }
        .confirmationDialog("Delete from the Library?",
                            isPresented: Binding(get: { pendingDelete != nil },
                                                 set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible,
                            presenting: pendingDelete) { item in
            Button("Delete", role: .destructive) {
                if selectedItemID == item.id { selectedItemID = nil }
                appState.performAction { try await appState.deleteLibraryItem(itemId: item.id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text("\u{201C}\(item.displayName)\u{201D} will be removed, with its summary. This can't be undone.")
        }
    }
}

struct MobileLibraryRow: View {
    let item: LibraryItem
    let density: ListDensity
    /// Nil under Advanced typefaces: the system headline.
    var headlineTheme: TypeTheme? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xsmall) {
            HStack(spacing: Spacing.xsmall) {
                if !item.isRead {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                }
                Label(item.type.label, systemImage: item.type.iconName)
                    .lineLimit(1)
                Spacer(minLength: Spacing.small)
                if item.isBookmarked {
                    Image(systemName: "bookmark.fill")
                        .accessibilityLabel("Saved")
                }
                Text(item.timeAgo)
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            Text(item.displayName)
                .modifier(MobileRowHeadlineFont(theme: headlineTheme, isRead: item.isRead))
                .foregroundStyle(item.isRead ? .secondary : .primary)
                .lineLimit(3)

            if density.showSummaryPreview, let summary = item.summaryShort, !summary.isEmpty {
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
        .padding(.vertical, density.verticalPadding)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(item.isRead ? "Read" : "Unread")
    }
}

/// A Library item in the reader: the same page as a feed article, without
/// Featured, which is for feed stories.
struct MobileLibraryReaderView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var systemScheme
    @State private var summarizingID: Int?
    @State private var reading = ArticleReading()
    @State private var showAsk = false

    private var theme: ArticleTheme { appState.settings.articleTheme }

    var body: some View {
        Group {
            if let detail = appState.selectedLibraryItemDetail {
                reader(detail, item: ReaderItem(libraryItem: detail))
            } else if appState.selectedLibraryItem != nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView("Nothing Selected",
                                       systemImage: "books.vertical",
                                       description: Text("Choose something from the Library to read it here."))
            }
        }
        .background(theme.palette.backgroundColor)
        .environment(\.colorScheme, theme.palette.colorScheme ?? systemScheme)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func reader(_ detail: LibraryItemDetail, item: ReaderItem) -> some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.large) {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    Text(item.title)
                        .modifier(MobileTitleFont(theme: appState.settings.headlineTheme))
                        .foregroundStyle(theme.palette.textColor)
                        .accessibilityAddTraits(.isHeader)
                    Text([item.source, item.readTime].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(theme.palette.secondaryTextColor)
                }
                if item.summaryFull != nil || item.summaryShort != nil || !item.keyPoints.isEmpty {
                    MobileSummaryCard(short: item.summaryShort,
                                      text: item.summaryFull ?? item.summaryShort,
                                      keyPoints: item.keyPoints,
                                      readTime: item.readTime,
                                      theme: theme,
                                      onCollapse: { withAnimation { proxy.scrollTo("summary", anchor: .top) } })
                        .id("summary")
                } else {
                    MobileSummaryPrompt(isWorking: summarizingID == detail.id,
                                        isDisabled: summarizingID != nil,
                                        theme: theme) { summarize(detail.id) }
                }
                if let content = item.content, !content.isEmpty {
                    MobileArticleBody(itemID: item.id, html: item.renderedContent,
                                      scrollProxy: proxy, reading: $reading)
                } else {
                    Text("This item has no text yet.")
                        .font(.callout)
                        .foregroundStyle(theme.palette.secondaryTextColor)
                }
            }
            .padding(Spacing.large)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .overlay(alignment: .top) { MobileReadingStrip(reading: reading, theme: theme) }
        }
        .id(detail.id)
        .scrollEdgeEffectStyle(.hard, for: .top)
        .sheet(isPresented: $showAsk) {
            MobileAskView(articleID: detail.id, title: item.title)
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    appState.performAction { try await appState.toggleLibraryItemBookmark(itemId: detail.id) }
                } label: {
                    Label(detail.isBookmarked ? "Remove from Saved" : "Save",
                          systemImage: detail.isBookmarked ? "bookmark.fill" : "bookmark")
                }
                Button {
                    showAsk = true
                } label: {
                    Label("Ask", systemImage: FeatureSymbol.ask)
                }
                Menu {
                    Button {
                        appState.performAction {
                            try await appState.markLibraryItemRead(itemId: detail.id, isRead: !detail.isRead)
                        }
                    } label: {
                        Label(detail.isRead ? "Mark as Unread" : "Mark as Read",
                              systemImage: detail.isRead ? "circle.fill" : "circle")
                    }
                    Button {
                        summarize(detail.id)
                    } label: {
                        Label(item.summaryFull == nil ? "Generate Summary" : "Summarize Again",
                              systemImage: "text.alignleft")
                    }
                    .disabled(summarizingID != nil)
                    if let url = item.url {
                        Divider()
                        ShareLink(item: url, subject: Text(item.title)) {
                            Label("Share…", systemImage: "square.and.arrow.up")
                        }
                        Button {
                            openURL(url)
                        } label: {
                            Label("Open in Safari", systemImage: "safari")
                        }
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
        }
    }

    private func summarize(_ id: Int) {
        guard summarizingID == nil else { return }
        summarizingID = id
        Task { @MainActor in
            defer { summarizingID = nil }
            do {
                try await appState.summarizeLibraryItem(itemId: id)
            } catch {
                if !error.isCancellation {
                    appState.error = error.localizedDescription
                }
            }
        }
    }
}

/// Adds a link to the Library and opens it.
struct MobileAddLinkSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let onAdded: (Int) -> Void

    @State private var link = ""
    @State private var summarize = true
    @State private var isAdding = false
    @State private var failure: String?

    private var trimmedLink: String {
        link.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://example.com/article", text: $link)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Toggle("Summarize it", isOn: $summarize)
                } header: {
                    Text("Link")
                }
                if let failure {
                    Section {
                        Label(failure, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(StatusTone.negative.accent)
                    }
                }
            }
            .navigationTitle("Add to Library")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isAdding {
                        ProgressView()
                    } else {
                        Button("Add", action: add)
                            .disabled(trimmedLink.isEmpty)
                    }
                }
            }
        }
    }

    private func add() {
        let url = trimmedLink
        guard !url.isEmpty, !isAdding else { return }
        isAdding = true
        failure = nil
        Task { @MainActor in
            defer { isAdding = false }
            do {
                try await appState.addURLToLibrary(url: url, autoSummarize: summarize)
                if let id = appState.selectedLibraryItem?.id { onAdded(id) }
                dismiss()
            } catch {
                failure = "Couldn't add that link. \(error.localizedDescription)"
            }
        }
    }
}
#endif
