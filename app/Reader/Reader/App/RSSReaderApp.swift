#if os(macOS)
import SwiftUI
import CoreSpotlight
import UserNotifications
import UniformTypeIdentifiers
import DPUI

/// The Mac app. Started from `ReaderMac/main.swift`: `@main` can't sit in a
/// library target, and this code is in one (ReaderKit) so the iOS app can
/// share it.
public struct RSSReaderApp: App {
    @StateObject private var appState = AppState()
    @StateObject private var fontSizes = PaneFontSizes()
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var isExporting = false
    @State private var showSetupWizard = false
    @State private var hasCheckedForAPIKey = false

    public init() {
        // EB Garamond and Courier Prime ship inside DPUI, not macOS.
        BundledFont.registerAll()
    }

    public var body: some Scene {
        // The id names the saved window frame ("main-AppWindow-1"). Without
        // one, AppKit's autosave name is the content view's type name, which
        // changes with every build, so each update forgot the window's size.
        WindowGroup(id: "main") {
            MainView()
                .trackFocusedFontPane()
                .environmentObject(appState)
                .environmentObject(fontSizes)
                .frame(minWidth: 900, minHeight: 600)
                .onAppear {
                    Task {
                        await appState.startServer()
                        // Setup notification categories
                        NotificationService.shared.setupNotificationCategories()

                        // Start newsletter watcher if auto-import is enabled
                        await NewsletterWatcherService.shared.startWatchingIfEnabled()

                        // Story threads, if View > Group by Story was left on
                        await appState.loadStoryThreads()

                        // Check if we need to show the setup wizard (no API keys configured)
                        if !hasCheckedForAPIKey {
                            hasCheckedForAPIKey = true
                            await checkForSetupWizard()
                        }
                    }
                }
                .onContinueUserActivity(CSSearchableItemActionType, perform: handleSpotlightActivity)
                .sheet(isPresented: $showSetupWizard) {
                    SetupWizardView {
                        // Wizard completed - server will already have been restarted
                        showSetupWizard = false
                    }
                    .environmentObject(appState)
                }
        }
        // A first launch opens wide enough for the sidebar, a list whose rows
        // have room for a headline beside a picture, and a readable article.
        .defaultSize(width: 1280, height: 800)
        .commands {
            // File menu
            CommandGroup(replacing: .newItem) {
                Button("Add Feed...") {
                    DispatchQueue.main.async {
                        appState.showAddFeed = true
                    }
                }
                .keyboardShortcut("n", modifiers: .command)

                Divider()

                Button("Add to Library...") {
                    DispatchQueue.main.async {
                        appState.showAddToLibrary = true
                    }
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])

                Button("Newsletter Setup...") {
                    showSetupWizard = true
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Divider()

                Button("Import OPML...") {
                    DispatchQueue.main.async {
                        appState.showImportOPML = true
                    }
                }
                .keyboardShortcut("i", modifiers: [.command, .shift])

                Button("Export OPML...") {
                    exportOPML()
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(appState.feeds.isEmpty)

                Divider()

                Button(appState.showLibrary ? "Refresh Library" : "Refresh Feeds") {
                    Task {
                        if appState.showLibrary { await appState.loadLibraryItems() }
                        else { try? await appState.refreshFeeds() }
                    }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            }

            // Go menu
            CommandMenu("Go") {
                Button("Quick Open...") {
                    DispatchQueue.main.async {
                        appState.showQuickOpen = true
                    }
                }
                .keyboardShortcut("k", modifiers: .command)

                Divider()

                Button("Next Item") {
                    appState.navigateToNextArticle()
                }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(appState.showLibrary ? appState.visibleLibraryItems.isEmpty : appState.groupedArticles.flatMap { $0.articles }.isEmpty)

                Button("Previous Item") {
                    appState.navigateToPreviousArticle()
                }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(appState.showLibrary ? appState.visibleLibraryItems.isEmpty : appState.groupedArticles.flatMap { $0.articles }.isEmpty)

                Button("Next Unread") { appState.navigateToNextUnread() }
                    .keyboardShortcut("]", modifiers: [.command, .option])
                    .disabled(!appState.hasNextUnread)

                savedSearchCommands
            }

            // View menu
            CommandGroup(after: .sidebar) {
                Divider()

                Button("Show All") {
                    DispatchQueue.main.async {
                        appState.selectedFilter = .all
                    }
                }
                .keyboardShortcut("1", modifiers: .command)

                Button("Show Unread") {
                    DispatchQueue.main.async {
                        appState.selectedFilter = .unread
                    }
                }
                .keyboardShortcut("2", modifiers: .command)

                Button("Show Saved") {
                    DispatchQueue.main.async {
                        appState.selectedFilter = .bookmarked
                    }
                }
                .keyboardShortcut("3", modifiers: .command)

                Button("Show Today") {
                    DispatchQueue.main.async {
                        appState.selectedFilter = .today
                    }
                }
                .keyboardShortcut("4", modifiers: .command)

                Divider()

                Button(appState.showLibrary ? "✓ Show Library" : "Show Library") {
                    DispatchQueue.main.async {
                        if appState.showLibrary {
                            appState.deselectLibrary()
                        } else {
                            appState.selectLibrary()
                        }
                    }
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])

                Divider()

                // Grouping options
                Picker("Group By", selection: Binding(
                    get: { appState.groupByMode },
                    set: { newMode in
                        Task {
                            await appState.setGroupByMode(newMode)
                        }
                    }
                )) {
                    ForEach(GroupByMode.allCases, id: \.self) { mode in
                        Text(mode.menuLabel).tag(mode)
                    }
                }
                .pickerStyle(.inline)

                storyCommands

                Divider()

                // Sorting options
                Picker("Sort By", selection: Binding(
                    get: { appState.showLibrary ? appState.librarySortOption : appState.sortOption },
                    set: { newOption in
                        if appState.showLibrary { appState.librarySortOption = newOption }
                        else { appState.sortOption = newOption }
                    }
                )) {
                    ForEach(ArticleSortOption.allCases, id: \.self) { option in
                        Text(option.label).tag(option)
                    }
                }
                .pickerStyle(.inline)

                Divider()

                Button("Toggle Sidebar") {
                    appState.sidebarVisible.toggle()
                }
                .keyboardShortcut("s", modifiers: [.command, .control])

                Button(appState.inspectorVisible ? "Hide Inspector" : "Show Inspector") {
                    appState.inspectorVisible.toggle()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(appState.activeReaderItem == nil)

                Divider()

                // Reader Mode shortcut lives on the bare `f` key
                // (handled by KeyboardShortcutManager) — ⌘F is the
                // reserved Find binding. Tooltip and menu omit the
                // chord; the bare key is the documented way.
                Button(appState.readerModeEnabled ? "Exit Reader Mode" : "Enter Reader Mode") {
                    appState.readerModeEnabled.toggle()
                }

                Divider()

                layoutCommands

                Divider()

                textSizeCommands
            }

            // Edit menu - Selection commands
            CommandGroup(after: .pasteboard) {
                Divider()

                Button("Select All Items") {
                    selectAllArticles()
                }
                .keyboardShortcut("a", modifiers: .command)

                Button("Clear Selection") {
                    DispatchQueue.main.async {
                        appState.selectedArticleIds.removeAll()
                        appState.selectedFeedIds.removeAll()
                        appState.setLibrarySelection([])
                    }
                }
                .keyboardShortcut(.escape)
                .disabled(appState.selectedArticleIds.isEmpty && appState.selectedFeedIds.isEmpty && appState.selectedLibraryItemIds.isEmpty)
            }

            // Article menu — wrapped in Groups so the top level stays
            // under SwiftUI's 10-element @CommandsBuilder cap (items past
            // the 10th are silently dropped).
            CommandMenu("Article") {
                Group {
                    Button("Open in Browser") {
                        if appState.showLibrary {
                            if let item = appState.selectedLibraryItem, item.type == .url { NSWorkspace.shared.open(item.url) }
                        } else if let article = appState.selectedArticle {
                            NSWorkspace.shared.open(article.originalUrl)
                        }
                    }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(appState.showLibrary ? appState.selectedLibraryItem?.type != .url : appState.selectedArticle == nil)

                    Divider()

                    Button("Share Article...") {
                        appState.shareArticle()
                    }
                    .keyboardShortcut(appState.showLibrary ? nil : KeyboardShortcut(".", modifiers: [.command, .shift]))
                    .disabled(appState.selectedArticle == nil)

                    Divider()

                    Button("Summarize Article") {
                        if let article = appState.selectedArticle {
                            Task {
                                try? await appState.summarizeArticle(articleId: article.id)
                            }
                        }
                    }
                    .keyboardShortcut(appState.showLibrary ? nil : KeyboardShortcut("s", modifiers: [.command, .shift]))
                    .disabled(appState.selectedArticle == nil || appState.selectedArticleDetail?.summaryFull != nil)

                    Button("Toggle Bookmark") {
                        if let article = appState.selectedArticle {
                            Task {
                                try? await appState.toggleBookmark(articleId: article.id)
                            }
                        }
                    }
                    .keyboardShortcut(appState.showLibrary ? nil : KeyboardShortcut("b", modifiers: .command))
                    .disabled(appState.selectedArticle == nil)
                }

                Group {
                    Divider()

                    Button("Copy Link") {
                        if let article = appState.selectedArticle {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(article.url.absoluteString, forType: .string)
                        }
                    }
                    .keyboardShortcut("l", modifiers: .command)
                    .disabled(appState.selectedArticle == nil)

                    Button("Copy Title") {
                        appState.copyArticleTitle()
                    }
                    .keyboardShortcut(appState.showLibrary ? nil : KeyboardShortcut("t", modifiers: [.command, .option]))
                    .disabled(appState.selectedArticle == nil)

                    Button("Copy Summary") {
                        appState.copyArticleSummary()
                    }
                    .keyboardShortcut(appState.showLibrary ? nil : KeyboardShortcut("c", modifiers: [.command, .option]))
                    .disabled(appState.selectedArticle == nil || appState.selectedArticleDetail?.summaryFull == nil && appState.selectedArticleDetail?.summaryShort == nil)
                }

                Group {
                    Divider()

                    Button("Mark as Read") {
                        markSelectedAsRead(true)
                    }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(appState.showLibrary ? appState.selectedLibraryItemIds.isEmpty : (appState.selectedArticle == nil && appState.selectedArticleIds.isEmpty))

                    Button("Mark as Unread") {
                        markSelectedAsRead(false)
                    }
                    .keyboardShortcut("u", modifiers: .command)
                    .disabled(appState.showLibrary ? appState.selectedLibraryItemIds.isEmpty : (appState.selectedArticle == nil && appState.selectedArticleIds.isEmpty))

                    Divider()

                    Button("Mark All as Read") {
                        Task {
                            try? await markCurrentFilterAsRead()
                        }
                    }
                    .keyboardShortcut("k", modifiers: [.command, .shift])
                }
            }

            // Feed menu
            CommandMenu("Feed") {
                Button("Manage Feeds...") {
                    DispatchQueue.main.async {
                        appState.showFeedManager = true
                    }
                }
                .keyboardShortcut("f", modifiers: [.command, .option])

                Divider()

                Button("Rename Feed...") {
                    if case .feed(let feedId) = appState.selectedFilter,
                       let feed = appState.feeds.first(where: { $0.id == feedId }) {
                        appState.feedBeingEdited = feed
                    }
                }
                .disabled(!isCurrentlyViewingFeed)

                Button("Mark Feed as Read") {
                    if case .feed(let feedId) = appState.selectedFilter {
                        Task {
                            try? await appState.markFeedRead(feedId: feedId)
                        }
                    }
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .disabled(!isCurrentlyViewingFeed)

                Divider()

                Button("Delete Feed") {
                    // This will be handled by the confirmation dialog in FeedListView
                    if case .feed(let feedId) = appState.selectedFilter {
                        Task {
                            try? await appState.deleteFeed(feedId: feedId)
                        }
                    }
                }
                .disabled(!isCurrentlyViewingFeed)
            }

            // Library menu — wrapped in Groups so the top level stays
            // under SwiftUI's 10-element @CommandsBuilder cap (items past
            // the 10th are silently dropped).
            CommandMenu("Library") {
                Group {
                    // Navigation toggle to enter Library — the canonical
                    // ⇧⌘L binding lives on the View menu's "Show Library"
                    // toggle so the same key both enters and exits.
                    Button("Open Library") {
                        DispatchQueue.main.async {
                            if !appState.showLibrary {
                                appState.selectLibrary()
                            }
                        }
                    }

                    Divider()

                    // The canonical ⇧⌘A binding lives on File menu's
                    // "Add to Library..." — same target, single owner.
                    Button("Add to Library...") {
                        DispatchQueue.main.async {
                            appState.showAddToLibrary = true
                        }
                    }

                    Button("Add File to Library...") {
                        appState.openFilePickerForLibrary()
                    }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                }

                Group {
                    Divider()

                    Button("Share Library Item...") {
                        appState.shareLibraryItem()
                    }
                    .keyboardShortcut(appState.showLibrary ? KeyboardShortcut(".", modifiers: [.command, .shift]) : nil)
                    .disabled(appState.selectedLibraryItem == nil)

                    Divider()

                    Button("Copy Library Item Title") {
                        appState.copyLibraryItemTitle()
                    }
                    .keyboardShortcut(appState.showLibrary ? KeyboardShortcut("t", modifiers: [.command, .option]) : nil)
                    .disabled(appState.selectedLibraryItem == nil)

                    Button("Copy Library Item Summary") {
                        appState.copyLibraryItemSummary()
                    }
                    .keyboardShortcut(appState.showLibrary ? KeyboardShortcut("c", modifiers: [.command, .option]) : nil)
                    .disabled(appState.selectedLibraryItem == nil || appState.selectedLibraryItemDetail?.summaryFull == nil && appState.selectedLibraryItemDetail?.summaryShort == nil)
                }

                Group {
                    Divider()

                    Button("Summarize Library Item") {
                        if let item = appState.selectedLibraryItem {
                            Task {
                                try? await appState.summarizeLibraryItem(itemId: item.id)
                            }
                        }
                    }
                    .keyboardShortcut(appState.showLibrary ? KeyboardShortcut("s", modifiers: [.command, .shift]) : nil)
                    .disabled(appState.selectedLibraryItem == nil || appState.selectedLibraryItemDetail?.summaryFull != nil)

                    Button("Toggle Library Bookmark") {
                        if let item = appState.selectedLibraryItem {
                            Task {
                                try? await appState.toggleLibraryItemBookmark(itemId: item.id)
                            }
                        }
                    }
                    .keyboardShortcut(appState.showLibrary ? KeyboardShortcut("b", modifiers: .command) : nil)
                    .disabled(appState.selectedLibraryItem == nil)

                    Divider()

                    Button("Delete Library Item") {
                        if let item = appState.selectedLibraryItem {
                            Task {
                                try? await appState.deleteLibraryItem(itemId: item.id)
                            }
                        }
                    }
                    .keyboardShortcut(.delete, modifiers: .command)
                    .disabled(appState.selectedLibraryItem == nil)
                }
            }

            // Reader menu — every item is rendered from ReaderAction.all, so
            // this menu, the reader toolbar, and the reader's overflow menu
            // can't drift. One ForEach also keeps the group at 3 elements,
            // well under the 10-element @CommandsBuilder cap.
            CommandMenu("Reader") {
                Menu("Section") {
                    ForEach(DetailTab.allCases, id: \.self) { tab in
                        Button(tab.title) { appState.pendingDetailTab = tab }
                    }
                }.disabled(appState.activeReaderItem == nil)

                Divider()

                ForEach(Array(ReaderAction.all.enumerated()), id: \.element.id) { index, action in
                    // Divider between the source and intelligence runs, etc.
                    if index > 0, ReaderAction.all[index - 1].section != action.section {
                        Divider()
                    }
                    Button(action.title(for: appState.activeReaderItem)) {
                        appState.pendingReaderCommand = action.command
                    }
                    .keyboardShortcut(action.shortcut)
                    // Shown disabled rather than hidden, per MACUX.md — the
                    // reader's own task state isn't visible from here, so
                    // availability and the selection are the only gates.
                    .disabled(!action.isEnabled(
                        for: appState.activeReaderItem,
                        activity: ReaderActivity(hasSelection: !appState.readerSelection.isEmpty)))
                }
            }

            // Help menu
            CommandGroup(replacing: .help) {
                Button("AI Setup Wizard...") {
                    showSetupWizard = true
                }
            }
        }

        #if os(macOS)
        Settings {
            SettingsView()
                .environmentObject(appState)
        }
        #endif
    }

    private var isCurrentlyViewingFeed: Bool {
        if case .feed = appState.selectedFilter {
            return true
        }
        return false
    }

    private func selectAllArticles() {
        if appState.showLibrary {
            appState.setLibrarySelection(Set(appState.visibleLibraryItems.map(\.id)))
            return
        }
        let allIds = appState.groupedArticles.flatMap { $0.articles }.map { $0.id }
        DispatchQueue.main.async {
            appState.selectedArticleIds = Set(allIds)
        }
    }

    private func markSelectedAsRead(_ isRead: Bool) {
        Task {
            if appState.showLibrary {
                await appState.markLibraryItemsRead(ids: appState.selectedLibraryItemIds, isRead: isRead)
                return
            }
            if !appState.selectedArticleIds.isEmpty {
                try? await appState.bulkMarkRead(
                    articleIds: Array(appState.selectedArticleIds),
                    isRead: isRead
                )
                await MainActor.run {
                    appState.selectedArticleIds.removeAll()
                }
            } else if let article = appState.selectedArticle {
                try? await appState.markRead(articleId: article.id, isRead: isRead)
            }
        }
    }

    private func markCurrentFilterAsRead() async throws {
        switch appState.selectedFilter {
        case .library:
            await appState.markLibraryItemsRead(ids: Set(appState.visibleLibraryItems.map(\.id)), isRead: true)
        case .all, .unread:
            try await appState.markAllRead()
        case .today, .bookmarked, .featured, .summarized, .unsummarized, .topic, .savedSearch:
            let ids = appState.filteredArticles.map { $0.id }
            try await appState.bulkMarkRead(articleIds: ids)
        case .feed(let feedId):
            try await appState.markFeedRead(feedId: feedId)
        }
    }

    // MARK: - Setup Wizard

    private func checkForSetupWizard() async {
        // Check if any API key is configured in Keychain
        let hasAPIKey = KeychainService.shared.hasAnyAPIKey()

        if !hasAPIKey {
            // Show setup wizard on first launch
            await MainActor.run {
                showSetupWizard = true
            }
        }
    }

    // MARK: - Spotlight Integration

    private func handleSpotlightActivity(_ userActivity: NSUserActivity) {
        if let articleId = SpotlightService.articleId(from: userActivity) {
            Task {
                await appState.openArticleFromSpotlight(articleId: articleId)
            }
        }
    }

    // MARK: - OPML Export

    /// Go > Pin Search, Unpin Search and Pinned Searches.
    @ViewBuilder
    private var savedSearchCommands: some View {
        Divider()
        Button("Pin Search") { Task { await appState.pinCurrentSearch() } }
            .keyboardShortcut(.pinSearch)
            .disabled(!appState.canPinSearch)
        Button("Unpin Search") {
            if let saved = appState.currentSavedSearch {
                Task { await appState.deleteSavedSearch(id: saved.id) }
            }
        }
        .disabled(appState.showLibrary || appState.currentSavedSearch == nil)
        Menu("Pinned Searches") {
            ForEach(appState.savedSearches) { saved in
                Button(saved.name) { appState.openSavedSearch(saved) }
            }
        }
        .disabled(appState.savedSearches.isEmpty)
    }

    /// View > Group by Story: same-event articles fold into one row with a
    /// count and a disclosure chevron. Off by default.
    @ViewBuilder
    private var storyCommands: some View {
        Toggle("Group by Story", isOn: Binding(
            get: { appState.groupByStory },
            set: { isOn in Task { await appState.setGroupByStory(isOn) } }
        ))
        .keyboardShortcut("g", modifiers: [.command, .control])
        Button("Expand All Stories") { appState.expandAllStories() }
            .disabled(!appState.groupByStory || appState.storyThreads.isEmpty)
        Button("Collapse All Stories") { appState.collapseAllStories() }
            .disabled(!appState.groupByStory || appState.expandedStories.isEmpty)
    }

    /// View > Reading, Quoting and Writing Layout (BLUESKY.md): three
    /// arrangements, not modes. ⌥⌘1 to ⌥⌘3, because ⌘1 to ⌘4 pick a filter.
    @ViewBuilder
    private var layoutCommands: some View {
        ForEach(ReaderLayout.allCases) { layout in
            Button(layout.title) { appState.apply(layout) }
                .keyboardShortcut(layout.key, modifiers: [.command, .option])
        }
    }

    /// Text size, per pane (datapoints-common docs/UI-LANGUAGE.md, D3). The
    /// shortcuts act on the pane last focused or clicked; the submenu reaches
    /// every pane directly. The reader's size is its font size setting.
    @ViewBuilder
    private var textSizeCommands: some View {
        let pane = fontSizes.activePane
        Section("Text Size: \(pane.label)") {
            Button("Bigger") { increaseTextSize(pane) }
                .keyboardShortcut("=", modifiers: .command)
                .disabled(!canIncreaseTextSize(pane))
            Button("Smaller") { decreaseTextSize(pane) }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(!canDecreaseTextSize(pane))
            Button("Actual Size") { resetTextSize(pane) }
                .keyboardShortcut("0", modifiers: .command)
        }
        Menu("Text Size by Pane") {
            ForEach(FontPane.allCases) { p in
                Menu(p.isScaled ? "\(p.label) (\(Int((fontSizes.scale(for: p) * 100).rounded()))%)" : p.label) {
                    Button("Bigger") { increaseTextSize(p) }
                        .disabled(!canIncreaseTextSize(p))
                    Button("Smaller") { decreaseTextSize(p) }
                        .disabled(!canDecreaseTextSize(p))
                    Button("Actual Size") { resetTextSize(p) }
                }
            }
        }
    }

    private var readerFontSize: ArticleFontSize {
        appState.readerModeEnabled ? appState.settings.readerModeFontSize : appState.settings.articleFontSize
    }

    private func canIncreaseTextSize(_ pane: FontPane) -> Bool {
        pane.isScaled ? fontSizes.canIncrease(pane) : readerFontSize.canIncrease
    }

    private func canDecreaseTextSize(_ pane: FontPane) -> Bool {
        pane.isScaled ? fontSizes.canDecrease(pane) : readerFontSize.canDecrease
    }

    private func increaseTextSize(_ pane: FontPane) {
        if pane.isScaled { fontSizes.increase(pane) } else { appState.increaseFontSize() }
    }

    private func decreaseTextSize(_ pane: FontPane) {
        if pane.isScaled { fontSizes.decrease(pane) } else { appState.decreaseFontSize() }
    }

    private func resetTextSize(_ pane: FontPane) {
        if pane.isScaled { fontSizes.reset(pane) } else { appState.resetFontSize() }
    }

    private func exportOPML() {
        Task {
            do {
                let opmlContent = try await appState.exportOPML()

                // Show save panel
                await MainActor.run {
                    let savePanel = NSSavePanel()
                    savePanel.title = "Export OPML"
                    savePanel.nameFieldLabel = "Export As:"
                    savePanel.nameFieldStringValue = "feeds.opml"
                    savePanel.allowedContentTypes = [
                        UTType(filenameExtension: "opml") ?? .xml
                    ]
                    savePanel.canCreateDirectories = true

                    savePanel.begin { response in
                        if response == .OK, let url = savePanel.url {
                            do {
                                try opmlContent.write(to: url, atomically: true, encoding: .utf8)
                            } catch {
                                DispatchQueue.main.async {
                                    self.appState.error = "Failed to save OPML: \(error.localizedDescription)"
                                }
                            }
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    appState.error = "Failed to export OPML: \(error.localizedDescription)"
                }
            }
        }
    }
}

// MARK: - App Delegate

class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Set ourselves as the notification delegate
        UNUserNotificationCenter.current().delegate = self

        // DataPoints is a single-window app with no document model, so
        // automatic window tabbing buys nothing — and it costs something:
        // AppKit injects "Show Tab Bar" / "Show All Tabs" into the View menu
        // when the menu opens, and SwiftUI's next re-sync of the main menu
        // discards them, so they visibly appear and vanish. Opting out means
        // they're never injected and there's nothing to lose.
        // See MACAPP.md §View menu flicker.
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Clear dock badge on quit
        NSApplication.shared.dockTile.badgeLabel = nil
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// Handle notification when app is in foreground
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        // Show banner and play sound even when app is active
        return [.banner, .sound]
    }

    /// Handle notification tap/action
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let userInfo = response.notification.request.content.userInfo

        switch response.actionIdentifier {
        case UNNotificationDefaultActionIdentifier:
            // User tapped the notification - open the article if there's an ID
            if let articleId = userInfo["articleId"] as? Int {
                await MainActor.run {
                    // Post notification to open article
                    NotificationCenter.default.post(
                        name: .openArticleFromNotification,
                        object: nil,
                        userInfo: ["articleId": articleId]
                    )
                }
            }

        case "MARK_READ":
            // Mark articles as read (would need to pass article IDs through userInfo)
            break

        case "BOOKMARK":
            // Bookmark the article
            if let articleId = userInfo["articleId"] as? Int {
                await MainActor.run {
                    NotificationCenter.default.post(
                        name: .bookmarkArticleFromNotification,
                        object: nil,
                        userInfo: ["articleId": articleId]
                    )
                }
            }

        default:
            break
        }
    }
}

// MARK: - Notification Names

extension Notification.Name {
    static let openArticleFromNotification = Notification.Name("openArticleFromNotification")
    static let bookmarkArticleFromNotification = Notification.Name("bookmarkArticleFromNotification")
}
#endif
