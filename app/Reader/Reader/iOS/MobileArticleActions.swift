#if os(iOS)
import SwiftUI

extension AppState {
    /// Runs an article action from a button or swipe. A failure shows in the
    /// shell's alert, as it does on the Mac.
    func performAction(_ action: @escaping @MainActor () async throws -> Void) {
        Task { @MainActor in
            do {
                try await action()
            } catch {
                if error.isOffline {
                    self.error = "You're offline, so that change wasn't saved. Try again when you're connected."
                } else if !error.isCancellation {
                    self.error = error.localizedDescription
                }
            }
        }
    }

    func toggleRead(_ article: Article) {
        performAction { try await self.markRead(articleId: article.id, isRead: !article.isRead) }
    }

    func toggleSaved(_ article: Article) {
        performAction { try await self.toggleBookmark(articleId: article.id) }
    }
}

/// The read and save buttons a row offers in its swipe actions and its
/// context menu, so the two always agree.
struct MobileReadButton: View {
    @EnvironmentObject private var appState: AppState
    let article: Article

    var body: some View {
        Button {
            appState.toggleRead(article)
        } label: {
            Label(article.isRead ? "Mark as Unread" : "Mark as Read",
                  systemImage: article.isRead ? "circle.fill" : "circle")
        }
    }
}

struct MobileSaveButton: View {
    @EnvironmentObject private var appState: AppState
    let article: Article

    var body: some View {
        Button {
            appState.toggleSaved(article)
        } label: {
            Label(article.isBookmarked ? "Remove from Saved" : "Save",
                  systemImage: article.isBookmarked ? "bookmark.slash" : "bookmark")
        }
    }
}
#endif
