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

    /// What a quote is cited to.
    struct Source: Equatable {
        let title: String
        let url: URL?

        /// The line under the quote, as Composer writes it: an em dash, then
        /// the outlet (the link's host, without `www.`) linked to the article.
        var attribution: String {
            guard let url, let host = url.host(), !host.isEmpty else {
                return "— " + (title.isEmpty ? "Source" : title)
            }
            var outlet = host
            for prefix in ["www.", "m.", "amp."] where outlet.hasPrefix(prefix) {
                outlet.removeFirst(prefix.count)
                break
            }
            let link = url.absoluteString
                .replacingOccurrences(of: "(", with: "%28")
                .replacingOccurrences(of: ")", with: "%29")
            return "— [\(outlet)](\(link))"
        }
    }

    /// The source as a JavaScript object literal for the article page, or
    /// `null`. Safe inside a `<script>` element.
    static func scriptLiteral(for source: Source?) -> String {
        guard let source,
              let data = try? JSONSerialization.data(withJSONObject: ["attribution": source.attribution]),
              let json = String(data: data, encoding: .utf8) else { return "null" }
        return json.replacingOccurrences(of: "<", with: "\\u003C")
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
