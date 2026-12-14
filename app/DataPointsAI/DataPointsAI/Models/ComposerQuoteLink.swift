import Foundation

/// The `composer://quote` link that carries a selected passage to Composer
/// (Reader > Quote to Draft). Composer appends it to its current draft as a
/// blockquote with a citation; its `QuoteLink` reads the same query items.
enum ComposerQuoteLink {
    static let composerBundleID = "com.tcarmody.composer"

    /// Composer cuts longer passages at the same length.
    static let maxLength = 20_000

    enum Failure: LocalizedError {
        case composerUnavailable

        var errorDescription: String? {
            "Couldn’t reach Composer. Install or open Composer, then quote again."
        }
    }

    /// `nil` when there is nothing to quote.
    static func url(text: String, articleURL: URL?, title: String, composerItemID: String?) -> URL? {
        let passage = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !passage.isEmpty else { return nil }
        var parts = URLComponents()
        parts.scheme = "composer"
        parts.host = "quote"
        var items = [URLQueryItem(name: "text", value: String(passage.prefix(maxLength)))]
        if let articleURL { items.append(URLQueryItem(name: "url", value: articleURL.absoluteString)) }
        if !title.isEmpty { items.append(URLQueryItem(name: "title", value: title)) }
        if let composerItemID, !composerItemID.isEmpty {
            items.append(URLQueryItem(name: "item", value: composerItemID))
        }
        parts.queryItems = items
        return parts.url
    }
}
