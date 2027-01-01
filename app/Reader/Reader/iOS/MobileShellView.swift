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
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var showSettings = false

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            MobileSidebarView(selection: $sidebarSelection, showSettings: $showSettings)
        } content: {
            MobileArticleListView(selectedArticleID: $selectedArticleID)
        } detail: {
            MobileReaderView()
        }
        .task {
            // The Library arrives with a later step; a saved Library
            // selection from a shared settings file falls back to All.
            if appState.selectedFilter == .library { appState.selectedFilter = .all }
            sidebarSelection = appState.selectedFilter
            await appState.startServer()
        }
        .onChange(of: sidebarSelection) { _, filter in
            guard let filter, filter != appState.selectedFilter else { return }
            selectedArticleID = nil
            appState.selectedArticle = nil
            appState.selectedArticleDetail = nil
            if case .savedSearch(let id, _) = filter,
               let saved = appState.savedSearches.first(where: { $0.id == id }) {
                appState.openSavedSearch(saved)
                return
            }
            appState.selectedFilter = filter
            Task { await appState.reloadArticles() }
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
        .sheet(isPresented: $showSettings) {
            MobileSettingsView(onSignOut: {
                showSettings = false
                onSignOut()
            })
        }
    }
}

/// Step 3 holds only what sign-in needs; appearance settings come with the
/// reading actions.
struct MobileSettingsView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let onSignOut: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Backend") {
                    LabeledContent("Status", value: appState.serverStatus.statusText)
                    Button("Sign Out", role: .destructive, action: onSignOut)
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
}
#endif
