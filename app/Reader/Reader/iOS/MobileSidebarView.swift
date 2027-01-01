#if os(iOS)
import SwiftUI
import DPUI

/// Where the Mac app's sidebar goes on iOS: the smart filters, feeds by
/// category, newsletters, topics and pinned searches.
struct MobileSidebarView: View {
    @EnvironmentObject private var appState: AppState
    @Binding var selection: ArticleFilter?
    @Binding var showSettings: Bool

    var body: some View {
        List(selection: $selection) {
            Section {
                filterRow(.today, "Today", "sun.max")
                filterRow(.unread, "Unread", "circle.fill", count: appState.totalUnreadCount)
                filterRow(.all, "All Articles", "tray.full")
                filterRow(.bookmarked, "Saved", "bookmark")
                filterRow(.featured, "Featured", "star")
                filterRow(.library, "Library", "books.vertical")
            }

            if !appState.savedSearches.isEmpty {
                Section("Pinned Searches") {
                    ForEach(appState.savedSearches) { saved in
                        Label(saved.name, systemImage: "pin")
                            .tag(ArticleFilter.savedSearch(saved.id, saved.query))
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    Task { await appState.deleteSavedSearch(id: saved.id) }
                                } label: {
                                    Label("Unpin", systemImage: "pin.slash")
                                }
                            }
                    }
                }
            }

            ForEach(appState.feedsByCategory, id: \.category) { group in
                Section(group.category ?? "Feeds") {
                    ForEach(group.feeds) { feed in
                        feedRow(feed)
                    }
                }
            }

            if !appState.newsletterFeeds.isEmpty {
                Section("Newsletters") {
                    ForEach(appState.newsletterFeeds) { feed in
                        feedRow(feed)
                    }
                }
            }

            if !appState.currentTopics.isEmpty {
                Section("Topics") {
                    ForEach(appState.currentTopics, id: \.label) { topic in
                        Label(topic.label, systemImage: FeatureSymbol.topics)
                            .badge(topic.count)
                            .tag(ArticleFilter.topic(topic.label, topic.articleIds ?? []))
                    }
                }
            }
        }
        .navigationTitle("Reader")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showSettings = true
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
            }
        }
        .overlay {
            if appState.feeds.isEmpty, let problem = connectionProblem {
                ContentUnavailableView("Can't Reach the Backend",
                                       systemImage: "wifi.exclamationmark",
                                       description: Text(problem))
            }
        }
        .refreshable {
            await appState.refresh()
        }
    }

    private var connectionProblem: String? {
        if case .unhealthy(let error) = appState.serverStatus { return error }
        return nil
    }

    private func filterRow(_ filter: ArticleFilter, _ title: String, _ symbol: String, count: Int = 0) -> some View {
        Label(title, systemImage: symbol)
            .badge(count)
            .tag(filter)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(count > 0 ? "\(count) unread" : "")
            .accessibilityAddTraits(.isButton)
    }

    private func feedRow(_ feed: Feed) -> some View {
        Label(feed.name, systemImage: feed.fetchError == nil ? "dot.radiowaves.up.forward" : "exclamationmark.triangle")
            .badge(feed.unreadCount)
            .tag(ArticleFilter.feed(feed.id))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(feed.name)
            .accessibilityValue(feed.unreadCount > 0 ? "\(feed.unreadCount) unread" : "")
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(feed.fetchError == nil ? "" : "This feed's last fetch failed")
    }
}
#endif
