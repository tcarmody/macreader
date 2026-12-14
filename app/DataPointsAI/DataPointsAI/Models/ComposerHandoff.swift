import Foundation

/// The result of sending an article or Library item to Composer, kept just
/// long enough to confirm it and offer "Open in Composer".
struct ComposerHandoff: Identifiable, Equatable {
    let id = UUID()
    let alreadyExisted: Bool
    /// `composer://item/<id>`; Composer opens the item when it receives it.
    let url: URL?

    /// Set for a quote: the confirmation says so and offers no link, since
    /// the passage went to whichever draft Composer has open.
    var isQuote = false

    init(alreadyExisted: Bool, url: URL?) {
        self.alreadyExisted = alreadyExisted
        self.url = url
    }

    static var quote: ComposerHandoff {
        var handoff = ComposerHandoff(alreadyExisted: false, url: nil)
        handoff.isQuote = true
        return handoff
    }

    init(response: APIClient.PromoteToComposerResponse) {
        self.init(alreadyExisted: response.alreadyExisted, url: URL(string: response.composerUrl))
    }

    var message: String {
        if isQuote { return "Quoted to Draft" }
        return alreadyExisted ? "Already in Composer" : "Sent to Composer"
    }
}
