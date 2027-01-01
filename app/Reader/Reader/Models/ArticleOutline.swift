import Foundation

/// An article's headings, for the "In this article" list, and the article's
/// HTML with those headings marked so the page can say where each one is.
nonisolated struct ArticleOutline: Equatable, Sendable {
    nonisolated struct Item: Equatable, Identifiable, Sendable {
        /// Position in the article, and the heading's `data-outline` value.
        let index: Int
        let text: String
        /// 1 for the article's top-level sections, 2 for those beneath them.
        let depth: Int
        var id: Int { index }
    }

    /// The article HTML, with each outlined heading marked `data-outline="n"`.
    let html: String
    let items: [Item]

    /// An article needs this many headings before an outline is worth showing.
    static let minimumItems = 3

    var isWorthShowing: Bool { items.count >= Self.minimumItems }

    /// Headings h1 to h3 count. The shallowest level the article uses becomes
    /// depth 1 and everything deeper depth 2, so an article written entirely
    /// in h3s still gets a flat outline. Empty headings, and ones too long to
    /// be a heading, are left out and left unmarked.
    init(html: String) {
        guard let pattern = try? NSRegularExpression(
            pattern: #"<h([1-3])\b([^>]*)>(.*?)</h\1\s*>"#,
            options: [.caseInsensitive, .dotMatchesLineSeparators])
        else {
            self.html = html
            items = []
            return
        }
        let source = html as NSString
        var marked = ""
        var cursor = 0
        var found: [(level: Int, text: String)] = []
        for match in pattern.matches(in: html, range: NSRange(location: 0, length: source.length)) {
            let inner = source.substring(with: match.range(at: 3))
            let text = Self.plainText(inner)
            guard !text.isEmpty, text.count <= 140 else { continue }
            let level = source.substring(with: match.range(at: 1))
            let attributes = source.substring(with: match.range(at: 2))
            marked += source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            marked += "<h\(level)\(attributes) data-outline=\"\(found.count)\">\(inner)</h\(level)>"
            cursor = match.range.location + match.range.length
            found.append((Int(level) ?? 2, text))
        }
        guard !found.isEmpty else {
            self.html = html
            items = []
            return
        }
        marked += source.substring(from: cursor)
        let top = found.map(\.level).min() ?? 1
        self.html = marked
        items = found.enumerated().map { index, heading in
            Item(index: index, text: heading.text, depth: heading.level == top ? 1 : 2)
        }
    }

    /// The outline item being read: the last heading at or above a line a
    /// little below the top of the visible page. Nil before the first heading.
    /// `headingTops` and `viewTop` are in the same coordinates.
    static func activeIndex(headingTops: [CGFloat], viewTop: CGFloat, offset: CGFloat = 96) -> Int? {
        var active: Int?
        for (index, top) in headingTops.enumerated() {
            guard top <= viewTop + offset else { break }
            active = index
        }
        return active
    }

    /// In the page: tells the app where each marked heading is, measured from
    /// the top of the document. Called whenever the page's height is reported.
    static let reportScript = """
    function reportOutline() {
        var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.outlineHandler;
        if (!handler) return;
        var tops = [];
        document.querySelectorAll('[data-outline]').forEach(function(heading) {
            tops.push(heading.getBoundingClientRect().top + window.scrollY);
        });
        handler.postMessage(tops);
    }
    """

    private static let entities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        "rsquo": "\u{2019}", "lsquo": "\u{2018}", "rdquo": "\u{201D}", "ldquo": "\u{201C}",
        "ndash": "\u{2013}", "mdash": "\u{2014}", "hellip": "\u{2026}",
    ]

    private static func plainText(_ html: String) -> String {
        var text = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        if let entity = try? NSRegularExpression(pattern: "&(#x?[0-9a-fA-F]+|[a-zA-Z]+);") {
            let source = text as NSString
            var out = ""
            var cursor = 0
            for match in entity.matches(in: text, range: NSRange(location: 0, length: source.length)) {
                out += source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                let name = source.substring(with: match.range(at: 1))
                out += decoded(name) ?? source.substring(with: match.range)
                cursor = match.range.location + match.range.length
            }
            text = out + source.substring(from: cursor)
        }
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func decoded(_ name: String) -> String? {
        if name.hasPrefix("#x") || name.hasPrefix("#X") {
            return UInt32(name.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String($0) }
        }
        if name.hasPrefix("#") {
            return UInt32(name.dropFirst(), radix: 10).flatMap(Unicode.Scalar.init).map { String($0) }
        }
        return entities[name.lowercased()]
    }
}
