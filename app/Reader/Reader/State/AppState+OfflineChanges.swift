import Foundation

/// Read and saved states set without a network (iOS). They show at once,
/// wait on disk, and go to the backend when it answers again.
extension AppState {
    func loadOfflineChanges() {
        pendingOfflineChanges = offlineChangeStore.load()
    }

    /// Keeps a change the backend couldn't be told about, and shows it.
    func queueOfflineChange(articleIds: [Int], isRead: Bool? = nil, isBookmarked: Bool? = nil) {
        pendingOfflineChanges.record(articleIds: articleIds, isRead: isRead, isBookmarked: isBookmarked)
        offlineChangeStore.save(pendingOfflineChanges)
        applyOfflineChanges()
    }

    /// The backend took a newer state for these articles, so an older one
    /// still waiting must not be sent after it.
    func forgetOfflineChanges(articleIds: [Int], read: Bool = false, bookmark: Bool = false) {
        guard !pendingOfflineChanges.isEmpty else { return }
        pendingOfflineChanges.forget(articleIds: articleIds, read: read, bookmark: bookmark)
        offlineChangeStore.save(pendingOfflineChanges)
    }

    func clearOfflineChanges() {
        pendingOfflineChanges = [:]
        offlineChangeStore.save([:])
    }

    /// Puts the waiting states over what was loaded: a saved copy of a list
    /// or an article still has the states from before the change.
    func applyOfflineChanges() {
        guard !pendingOfflineChanges.isEmpty else { return }
        for index in articles.indices {
            guard let change = pendingOfflineChanges[articles[index].id] else { continue }
            if let isRead = change.isRead, articles[index].isRead != isRead {
                articles[index].isRead = isRead
            }
            if let isBookmarked = change.isBookmarked, articles[index].isBookmarked != isBookmarked {
                articles[index].isBookmarked = isBookmarked
            }
        }
        if let id = selectedArticleDetail?.id, let change = pendingOfflineChanges[id] {
            if let isRead = change.isRead { selectedArticleDetail?.isRead = isRead }
            if let isBookmarked = change.isBookmarked { selectedArticleDetail?.isBookmarked = isBookmarked }
        }
    }

    /// Sends the waiting changes. Whatever can't be sent yet stays queued.
    func syncOfflineChanges() async {
        guard !pendingOfflineChanges.isEmpty, !isSyncingOfflineChanges else { return }
        isSyncingOfflineChanges = true
        defer { isSyncingOfflineChanges = false }

        let sent = pendingOfflineChanges
        let remaining = await apiClient.sendOfflineChanges(sent)
        pendingOfflineChanges = pendingOfflineChanges.merging(sent: sent, remaining: remaining)
        offlineChangeStore.save(pendingOfflineChanges)

        if remaining != sent, let feeds = try? await apiClient.getFeeds() {
            // Unread counts now include what was read offline.
            self.feeds = feeds
            updateDockBadge()
        }
    }
}
