import Foundation

/// The result of sending an article or Library item to Composer, kept just
/// long enough to confirm it and offer "Open in Composer".
struct ComposerHandoff: Identifiable, Equatable {
    let id = UUID()
    let alreadyExisted: Bool
    /// `composer://item/<id>`; Composer opens the item when it receives it.
    let url: URL?

    init(alreadyExisted: Bool, url: URL?) {
        self.alreadyExisted = alreadyExisted
        self.url = url
    }

    init(response: APIClient.PromoteToComposerResponse) {
        self.init(alreadyExisted: response.alreadyExisted, url: URL(string: response.composerUrl))
    }

    var message: String {
        alreadyExisted ? "Already in Composer" : "Sent to Composer"
    }
}
