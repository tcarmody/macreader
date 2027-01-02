#if os(iOS)
import SwiftUI
import DPUI

/// The signed-in app: sidebar, article list and reader. Three columns on an
/// iPad; on an iPhone the same split view collapses to a stack.
struct MobileShellView: View {
    @EnvironmentObject private var appState: AppState
    let onSignOut: () -> Void

    @State private var sidebarSelection: ArticleFilter?
    @State private var selectedArticleID: Article.ID?
    @State private var selectedLibraryItemID: LibraryItem.ID?
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var showSettings = false

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            MobileSidebarView(selection: $sidebarSelection, showSettings: $showSettings)
        } content: {
            if appState.showLibrary {
                MobileLibraryListView(selectedItemID: $selectedLibraryItemID)
            } else {
                MobileArticleListView(selectedArticleID: $selectedArticleID)
            }
        } detail: {
            if appState.showLibrary {
                MobileLibraryReaderView()
            } else {
                MobileReaderView()
            }
        }
        .task {
            // The app always opens on articles; a Library selection left in
            // the saved settings falls back to All.
            if appState.selectedFilter == .library { appState.selectedFilter = .all }
            sidebarSelection = appState.selectedFilter
            await appState.startServer()
        }
        .onChange(of: sidebarSelection) { _, filter in
            guard let filter, filter != appState.selectedFilter else { return }
            selectedArticleID = nil
            appState.selectedArticle = nil
            appState.selectedArticleDetail = nil
            selectedLibraryItemID = nil
            if filter == .library {
                // A search left in the field would filter the Library unseen.
                appState.searchQuery = ""
                appState.selectLibrary()
                return
            }
            var pinned: SavedSearch?
            if case .savedSearch(let id, _) = filter {
                pinned = appState.savedSearches.first { $0.id == id }
            }
            // Set the new filter before leaving the Library: leaving it while
            // it is still selected falls back to All Articles.
            appState.selectedFilter = pinned?.filter ?? filter
            if appState.showLibrary {
                // A Library search must not carry over to the articles.
                appState.searchQuery = ""
                appState.deselectLibrary()
            }
            if let pinned {
                // The Mac's sidebar runs a pinned search when it becomes
                // selected; here the shell does.
                Task { await appState.runSavedSearch(pinned) }
            } else {
                Task { await appState.reloadArticles() }
            }
        }
        // The filter can change from outside the sidebar: unpinning the
        // selected search falls back to All Articles.
        .onChange(of: appState.selectedFilter) { _, filter in
            guard sidebarSelection != filter else { return }
            sidebarSelection = filter
            Task { await appState.reloadArticles() }
        }
        .onChange(of: selectedLibraryItemID) { _, id in
            appState.setLibrarySelection(id.map { [$0] } ?? [])
        }
        .onChange(of: selectedArticleID) { _, id in
            guard let id else {
                appState.selectedArticle = nil
                appState.selectedArticleDetail = nil
                return
            }
            guard let article = appState.articles.first(where: { $0.id == id }) else { return }
            appState.selectedArticle = article
            Task { await appState.loadArticleDetail(for: article) }
        }
        .alert("Something Went Wrong", isPresented: Binding(
            get: { appState.error != nil },
            set: { if !$0 { appState.error = nil } }
        )) {
            Button("OK") { appState.error = nil }
        } message: {
            Text(appState.error ?? "")
        }
        .sheet(item: $appState.featureFlowArticle) { article in
            MobileFeatureSheet(article: article)
        }
        .sheet(isPresented: $showSettings) {
            MobileSettingsView(onSignOut: {
                showSettings = false
                onSignOut()
            })
        }
    }
}

/// Reading settings and sign-out. Appearance choices are kept on this device;
/// "mark as read on open" is the backend's setting, shared with the Mac.
struct MobileSettingsView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let onSignOut: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Reading") {
                    Picker("Theme", selection: local(\.articleTheme)) {
                        ForEach(ArticleTheme.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    Picker("Typefaces", selection: typeChoice) {
                        ForEach(TypeTheme.allCases) { theme in
                            Text(theme.label).tag(TypeTheme?.some(theme))
                        }
                        Divider()
                        Text("Advanced").tag(TypeTheme?.none)
                    }
                    if appState.settings.customTypefaces {
                        Picker("Content typeface", selection: local(\.contentTypeface)) {
                            ForEach(ContentTypeface.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                    }
                    Picker("Text size", selection: local(\.articleFontSize)) {
                        ForEach(ArticleFontSize.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    Picker("Line spacing", selection: local(\.articleLineSpacing)) {
                        ForEach(ArticleLineSpacing.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                }
                Section("Article List") {
                    Picker("Density", selection: local(\.listDensity)) {
                        ForEach(ListDensity.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    Toggle("Mark as read on open", isOn: Binding(
                        get: { appState.settings.markReadOnOpen },
                        set: { isOn in
                            var updated = appState.settings
                            updated.markReadOnOpen = isOn
                            appState.performAction { try await appState.updateSettings(updated) }
                        }
                    ))
                }
                Section {
                    if let email = appState.account.email {
                        LabeledContent("Signed in as", value: email)
                    }
                    LabeledContent("Status", value: appState.serverStatus.statusText)
                    if appState.account.isAdmin {
                        Toggle("View as Reader", isOn: Binding(
                            get: { appState.viewAsReader },
                            set: { isOn in Task { await appState.setViewAsReader(isOn) } }
                        ))
                    }
                    Button("Sign Out", role: .destructive, action: onSignOut)
                } header: {
                    Text("Account")
                } footer: {
                    if appState.account.isAdmin {
                        Text("View as Reader shows only the feeds and stories a reader can see.")
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    /// The Typefaces picker's selection: a type theme, or nil for Advanced,
    /// which shows the content typeface picker and uses the system headline.
    private var typeChoice: Binding<TypeTheme?> {
        Binding(
            get: { appState.settings.customTypefaces ? nil : appState.settings.typeTheme },
            set: { choice in
                if let choice { appState.settings.typeTheme = choice }
                appState.settings.customTypefaces = choice == nil
                appState.saveLocalSettings()
            })
    }

    /// A setting kept on this device: changed in place and saved at once.
    private func local<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { appState.settings[keyPath: keyPath] },
            set: { newValue in
                appState.settings[keyPath: keyPath] = newValue
                appState.saveLocalSettings()
            }
        )
    }
}
#endif
