import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: - HTML Entity Decoding

extension String {
    /// Decodes HTML entities (numeric and named) to their character equivalents
    var htmlDecoded: String {
        guard contains("&") else { return self }

        #if os(macOS)
        // Use NSAttributedString for comprehensive HTML entity decoding
        guard let data = self.data(using: .utf8),
              let attributedString = try? NSAttributedString(
                data: data,
                options: [
                    .documentType: NSAttributedString.DocumentType.html,
                    .characterEncoding: String.Encoding.utf8.rawValue
                ],
                documentAttributes: nil
              ) else {
            return self
        }

        return attributedString.string
        #else
        // On iOS the HTML importer runs WebKit on a nested run loop. Titles are
        // decoded inside list rows, and a run loop turning there re-enters
        // SwiftUI mid-update and aborts ("setting value during update").
        return decodingHTMLEntities()
        #endif
    }

    /// Decodes numeric entities and the common named ones without the HTML
    /// importer. Anything it doesn't recognise is left as written.
    func decodingHTMLEntities() -> String {
        guard contains("&") else { return self }

        var result = ""
        result.reserveCapacity(count)
        var rest = self[...]
        while let amp = rest.firstIndex(of: "&") {
            result += rest[..<amp]
            let tail = rest[amp...]
            // The longest entity name in the table is well under 12 characters.
            if let semi = tail.prefix(12).firstIndex(of: ";"),
               let decoded = Self.decodeEntity(tail[tail.index(after: amp)..<semi]) {
                result.append(decoded)
                rest = tail[tail.index(after: semi)...]
            } else {
                result.append("&")
                rest = tail.dropFirst()
            }
        }
        result += rest
        return result
    }

    private static func decodeEntity(_ name: Substring) -> Character? {
        if name.hasPrefix("#") {
            let digits = name.dropFirst()
            let code: UInt32?
            if digits.hasPrefix("x") || digits.hasPrefix("X") {
                code = UInt32(digits.dropFirst(), radix: 16)
            } else {
                code = UInt32(digits, radix: 10)
            }
            guard let code, let scalar = Unicode.Scalar(code) else { return nil }
            return Character(scalar)
        }
        return namedEntities[String(name)]
    }

    private static let namedEntities: [String: Character] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'",
        "nbsp": "\u{00A0}", "ensp": "\u{2002}", "emsp": "\u{2003}", "thinsp": "\u{2009}",
        "ndash": "–", "mdash": "—", "hellip": "…", "bull": "•", "middot": "·",
        "lsquo": "‘", "rsquo": "’", "sbquo": "‚", "ldquo": "“", "rdquo": "”", "bdquo": "„",
        "laquo": "«", "raquo": "»", "lsaquo": "‹", "rsaquo": "›", "prime": "′", "Prime": "″",
        "copy": "©", "reg": "®", "trade": "™", "deg": "°", "plusmn": "±", "times": "×",
        "divide": "÷", "minus": "−", "frac12": "½", "frac14": "¼", "frac34": "¾",
        "micro": "µ", "para": "¶", "sect": "§", "dagger": "†",
        "euro": "€", "pound": "£", "yen": "¥", "cent": "¢",
        "larr": "←", "rarr": "→", "uarr": "↑", "darr": "↓",
        "iexcl": "¡", "iquest": "¿", "szlig": "ß", "ccedil": "ç", "Ccedil": "Ç",
        "ntilde": "ñ", "Ntilde": "Ñ", "oslash": "ø", "Oslash": "Ø", "aring": "å", "Aring": "Å",
        "aelig": "æ", "AElig": "Æ",
        "agrave": "à", "aacute": "á", "acirc": "â", "atilde": "ã", "auml": "ä",
        "egrave": "è", "eacute": "é", "ecirc": "ê", "euml": "ë",
        "igrave": "ì", "iacute": "í", "icirc": "î", "iuml": "ï",
        "ograve": "ò", "oacute": "ó", "ocirc": "ô", "otilde": "õ", "ouml": "ö",
        "ugrave": "ù", "uacute": "ú", "ucirc": "û", "uuml": "ü",
        "Agrave": "À", "Aacute": "Á", "Acirc": "Â", "Auml": "Ä",
        "Egrave": "È", "Eacute": "É", "Ecirc": "Ê", "Euml": "Ë",
        "Iacute": "Í", "Oacute": "Ó", "Ocirc": "Ô", "Ouml": "Ö",
        "Uacute": "Ú", "Uuml": "Ü",
    ]
}

/// Article for list view (matches ArticleResponse from API)
struct Article: Identifiable, Codable, Hashable, Sendable {
    let id: Int
    let feedId: Int
    let url: URL
    let sourceUrl: URL?  // Original URL for aggregator articles
    let title: String
    let summaryShort: String?
    var isRead: Bool
    var isBookmarked: Bool
    let publishedAt: Date?
    let createdAt: Date

    // Enhanced metadata
    let readingTimeMinutes: Int?
    let author: String?
    let keyPoints: [String]?

    // AI enrichment state for list badges (optional for backward compatibility)
    let relatedLinkCount: Int?
    let hasChat: Bool?

    // Featured (admin-curated, globally visible)
    var isFeatured: Bool
    var featuredAt: Date?
    var featuredNote: String?

    // ISO8601 timestamp of when this article was sent to Composer; nil if not sent.
    var promotedToComposer: String?

    /// The story's lead image, when its page or feed offered one.
    var featuredImage: String? = nil

    enum CodingKeys: String, CodingKey {
        case id
        case feedId = "feed_id"
        case url
        case sourceUrl = "source_url"
        case title
        case summaryShort = "summary_short"
        case isRead = "is_read"
        case isBookmarked = "is_bookmarked"
        case publishedAt = "published_at"
        case createdAt = "created_at"
        case readingTimeMinutes = "reading_time_minutes"
        case author
        case keyPoints = "key_points"
        case relatedLinkCount = "related_link_count"
        case hasChat = "has_chat"
        case isFeatured = "is_featured"
        case featuredAt = "featured_at"
        case featuredNote = "featured_note"
        case promotedToComposer = "promoted_to_composer"
        case featuredImage = "featured_image"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        feedId = try c.decode(Int.self, forKey: .feedId)
        url = try c.decode(URL.self, forKey: .url)
        sourceUrl = try c.decodeIfPresent(URL.self, forKey: .sourceUrl)
        featuredImage = try c.decodeIfPresent(String.self, forKey: .featuredImage)
        title = try c.decode(String.self, forKey: .title)
        summaryShort = try c.decodeIfPresent(String.self, forKey: .summaryShort)
        isRead = try c.decode(Bool.self, forKey: .isRead)
        isBookmarked = try c.decode(Bool.self, forKey: .isBookmarked)
        publishedAt = try c.decodeIfPresent(Date.self, forKey: .publishedAt)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        readingTimeMinutes = try c.decodeIfPresent(Int.self, forKey: .readingTimeMinutes)
        author = try c.decodeIfPresent(String.self, forKey: .author)
        keyPoints = try c.decodeIfPresent([String].self, forKey: .keyPoints)
        relatedLinkCount = try c.decodeIfPresent(Int.self, forKey: .relatedLinkCount)
        hasChat = try c.decodeIfPresent(Bool.self, forKey: .hasChat)
        isFeatured = try c.decodeIfPresent(Bool.self, forKey: .isFeatured) ?? false
        featuredAt = try c.decodeIfPresent(Date.self, forKey: .featuredAt)
        featuredNote = try c.decodeIfPresent(String.self, forKey: .featuredNote)
        promotedToComposer = try c.decodeIfPresent(String.self, forKey: .promotedToComposer)
    }

    init(
        id: Int,
        feedId: Int,
        url: URL,
        sourceUrl: URL?,
        title: String,
        summaryShort: String?,
        isRead: Bool,
        isBookmarked: Bool,
        publishedAt: Date?,
        createdAt: Date,
        readingTimeMinutes: Int?,
        author: String?,
        keyPoints: [String]?,
        relatedLinkCount: Int?,
        hasChat: Bool?,
        isFeatured: Bool = false,
        featuredAt: Date? = nil,
        featuredNote: String? = nil,
        promotedToComposer: String? = nil
    ) {
        self.id = id
        self.feedId = feedId
        self.url = url
        self.sourceUrl = sourceUrl
        self.title = title
        self.summaryShort = summaryShort
        self.isRead = isRead
        self.isBookmarked = isBookmarked
        self.publishedAt = publishedAt
        self.createdAt = createdAt
        self.readingTimeMinutes = readingTimeMinutes
        self.author = author
        self.keyPoints = keyPoints
        self.relatedLinkCount = relatedLinkCount
        self.hasChat = hasChat
        self.isFeatured = isFeatured
        self.featuredAt = featuredAt
        self.featuredNote = featuredNote
        self.promotedToComposer = promotedToComposer
    }

    /// The best URL to open - prefers source URL over aggregator URL
    var originalUrl: URL { sourceUrl ?? url }

    /// The lead image's address, if it is one the app will load (https only).
    var featuredImageURL: URL? {
        guard let featuredImage, let url = URL(string: featuredImage), url.scheme?.lowercased() == "https" else { return nil }
        return url
    }

    /// Title with HTML entities decoded (smart quotes, etc.)
    var displayTitle: String { title.htmlDecoded }

    /// Preview text for article list — first key point when summarized, otherwise raw snippet
    var summaryPreview: String? { keyPoints?.first ?? summaryShort }

    /// Formatted reading time string (e.g., "5 min")
    var readingTimeDisplay: String? {
        guard let minutes = readingTimeMinutes, minutes > 0 else { return nil }
        return "\(minutes) min"
    }

    /// Human-readable time since published
    var timeAgo: String {
        guard let published = publishedAt else {
            return formatDate(createdAt)
        }
        return formatTimeAgo(published)
    }

    private func formatTimeAgo(_ date: Date) -> String {
        let now = Date()
        let interval = now.timeIntervalSince(date)

        if interval < 60 {
            return "Just now"
        } else if interval < 3600 {
            let minutes = Int(interval / 60)
            return "\(minutes)m ago"
        } else if interval < 86400 {
            let hours = Int(interval / 3600)
            return "\(hours)h ago"
        } else if interval < 604800 {
            let days = Int(interval / 86400)
            return "\(days)d ago"
        } else {
            return formatDate(date)
        }
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }
}

/// A related article link from Exa neural search
struct RelatedLink: Identifiable, Codable, Sendable {
    let id = UUID()
    let url: String
    let title: String
    let snippet: String
    let domain: String
    let publishedDate: String?
    let score: Double?

    enum CodingKeys: String, CodingKey {
        case url, title, snippet, domain
        case publishedDate = "published_date"
        case score
    }
}

/// Article with full summary for detail view (matches ArticleDetailResponse from API)
struct ArticleDetail: Identifiable, Codable, Sendable {
    let id: Int
    let feedId: Int
    let url: URL
    let sourceUrl: URL?  // Original URL for aggregator articles
    let title: String
    let content: String?
    let summaryShort: String?
    let summaryFull: String?
    let keyPoints: [String]?
    var isRead: Bool
    var isBookmarked: Bool
    let publishedAt: Date?
    let createdAt: Date

    // Enhanced extraction metadata
    let author: String?
    let readingTimeMinutes: Int?
    let wordCountValue: Int?
    let featuredImage: String?
    let hasCodeBlocks: Bool?
    let siteName: String?

    // Related links from Exa neural search
    let relatedLinks: [RelatedLink]?
    let relatedLinksError: String?

    // Why the last summarization attempt failed; nil once one succeeds.
    var summaryError: String? = nil

    // ISO8601 timestamp of when this article was sent to Composer; nil if not promoted.
    var promotedToComposer: String? = nil

    // Featured (admin-curated, globally visible)
    var isFeatured: Bool
    var featuredAt: Date?
    var featuredNote: String?

    enum CodingKeys: String, CodingKey {
        case id
        case feedId = "feed_id"
        case url
        case sourceUrl = "source_url"
        case title
        case content
        case summaryShort = "summary_short"
        case summaryFull = "summary_full"
        case keyPoints = "key_points"
        case isRead = "is_read"
        case isBookmarked = "is_bookmarked"
        case publishedAt = "published_at"
        case createdAt = "created_at"
        case author
        case readingTimeMinutes = "reading_time_minutes"
        case wordCountValue = "word_count"
        case featuredImage = "featured_image"
        case hasCodeBlocks = "has_code_blocks"
        case siteName = "site_name"
        case relatedLinks = "related_links"
        case relatedLinksError = "related_links_error"
        case summaryError = "summary_error"
        case promotedToComposer = "promoted_to_composer"
        case isFeatured = "is_featured"
        case featuredAt = "featured_at"
        case featuredNote = "featured_note"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        feedId = try c.decode(Int.self, forKey: .feedId)
        url = try c.decode(URL.self, forKey: .url)
        sourceUrl = try c.decodeIfPresent(URL.self, forKey: .sourceUrl)
        title = try c.decode(String.self, forKey: .title)
        content = try c.decodeIfPresent(String.self, forKey: .content)
        summaryShort = try c.decodeIfPresent(String.self, forKey: .summaryShort)
        summaryFull = try c.decodeIfPresent(String.self, forKey: .summaryFull)
        keyPoints = try c.decodeIfPresent([String].self, forKey: .keyPoints)
        isRead = try c.decode(Bool.self, forKey: .isRead)
        isBookmarked = try c.decode(Bool.self, forKey: .isBookmarked)
        publishedAt = try c.decodeIfPresent(Date.self, forKey: .publishedAt)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        author = try c.decodeIfPresent(String.self, forKey: .author)
        readingTimeMinutes = try c.decodeIfPresent(Int.self, forKey: .readingTimeMinutes)
        wordCountValue = try c.decodeIfPresent(Int.self, forKey: .wordCountValue)
        featuredImage = try c.decodeIfPresent(String.self, forKey: .featuredImage)
        hasCodeBlocks = try c.decodeIfPresent(Bool.self, forKey: .hasCodeBlocks)
        siteName = try c.decodeIfPresent(String.self, forKey: .siteName)
        relatedLinks = try c.decodeIfPresent([RelatedLink].self, forKey: .relatedLinks)
        relatedLinksError = try c.decodeIfPresent(String.self, forKey: .relatedLinksError)
        summaryError = try c.decodeIfPresent(String.self, forKey: .summaryError)
        promotedToComposer = try c.decodeIfPresent(String.self, forKey: .promotedToComposer)
        isFeatured = try c.decodeIfPresent(Bool.self, forKey: .isFeatured) ?? false
        featuredAt = try c.decodeIfPresent(Date.self, forKey: .featuredAt)
        featuredNote = try c.decodeIfPresent(String.self, forKey: .featuredNote)
    }

    init(
        id: Int,
        feedId: Int,
        url: URL,
        sourceUrl: URL?,
        title: String,
        content: String?,
        summaryShort: String?,
        summaryFull: String?,
        keyPoints: [String]?,
        isRead: Bool,
        isBookmarked: Bool,
        publishedAt: Date?,
        createdAt: Date,
        author: String?,
        readingTimeMinutes: Int?,
        wordCountValue: Int?,
        featuredImage: String?,
        hasCodeBlocks: Bool?,
        siteName: String?,
        relatedLinks: [RelatedLink]?,
        relatedLinksError: String?,
        promotedToComposer: String? = nil,
        isFeatured: Bool = false,
        featuredAt: Date? = nil,
        featuredNote: String? = nil
    ) {
        self.id = id
        self.feedId = feedId
        self.url = url
        self.sourceUrl = sourceUrl
        self.title = title
        self.content = content
        self.summaryShort = summaryShort
        self.summaryFull = summaryFull
        self.keyPoints = keyPoints
        self.isRead = isRead
        self.isBookmarked = isBookmarked
        self.publishedAt = publishedAt
        self.createdAt = createdAt
        self.author = author
        self.readingTimeMinutes = readingTimeMinutes
        self.wordCountValue = wordCountValue
        self.featuredImage = featuredImage
        self.hasCodeBlocks = hasCodeBlocks
        self.siteName = siteName
        self.relatedLinks = relatedLinks
        self.relatedLinksError = relatedLinksError
        self.promotedToComposer = promotedToComposer
        self.isFeatured = isFeatured
        self.featuredAt = featuredAt
        self.featuredNote = featuredNote
    }

    /// The best URL to open - prefers source URL over aggregator URL
    var originalUrl: URL { sourceUrl ?? url }

    /// Title with HTML entities decoded (smart quotes, etc.)
    var displayTitle: String { title.htmlDecoded }

    /// Human-readable time since published
    var timeAgo: String {
        guard let published = publishedAt else {
            return formatDate(createdAt)
        }
        return formatTimeAgo(published)
    }

    private func formatTimeAgo(_ date: Date) -> String {
        let now = Date()
        let interval = now.timeIntervalSince(date)

        if interval < 60 {
            return "Just now"
        } else if interval < 3600 {
            let minutes = Int(interval / 60)
            return "\(minutes)m ago"
        } else if interval < 86400 {
            let hours = Int(interval / 3600)
            return "\(hours)h ago"
        } else if interval < 604800 {
            let days = Int(interval / 86400)
            return "\(days)d ago"
        } else {
            return formatDate(date)
        }
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    /// Estimated reading time - uses API-provided value or calculates from content
    var estimatedReadTime: String? {
        // Prefer API-provided reading time
        if let minutes = readingTimeMinutes, minutes > 0 {
            return "\(minutes) min read"
        }

        // Fall back to calculating from content
        guard let content = content, !content.isEmpty else { return nil }

        // Strip HTML tags to get plain text
        let plainText = content.replacingOccurrences(
            of: "<[^>]+>",
            with: " ",
            options: .regularExpression
        )

        // Count words (split by whitespace)
        let words = plainText.split { $0.isWhitespace }
        let wc = words.count

        // Calculate minutes at 225 wpm (matching backend)
        let minutes = max(1, Int(ceil(Double(wc) / 225.0)))

        return "\(minutes) min read"
    }

    /// Word count of the article content - uses API-provided value or calculates
    var wordCount: Int? {
        // Prefer API-provided word count
        if let wc = wordCountValue, wc > 0 {
            return wc
        }

        // Fall back to calculating from content
        guard let content = content, !content.isEmpty else { return nil }

        let plainText = content.replacingOccurrences(
            of: "<[^>]+>",
            with: " ",
            options: .regularExpression
        )

        return plainText.split { $0.isWhitespace }.count
    }
}

/// Group of articles for display
struct ArticleGroup: Identifiable, Sendable {
    let id: String
    let title: String  // "Today", "Yesterday", "AI & Technology", etc.
    let articles: [Article]
    /// Story-thread roles by article id, when View > Group by Story is on.
    var storyRoles: [Int: StoryRole] = [:]
}

/// How to group articles in the list view
enum GroupByMode: String, CaseIterable, Sendable {
    case date = "date"
    case feed = "feed"
    case topic = "topic"

    var label: String {
        switch self {
        case .date: return "Date"
        case .feed: return "Feed"
        case .topic: return "Topic"
        }
    }

    var menuLabel: String {
        switch self {
        case .date: return "Group by Date"
        case .feed: return "Group by Feed"
        case .topic: return "Group by Topic"
        }
    }

    var iconName: String {
        switch self {
        case .date: return "calendar"
        case .feed: return "newspaper"
        case .topic: return FeatureSymbol.topics
        }
    }
}

/// How to sort articles within groups
enum ArticleSortOption: String, CaseIterable, Sendable {
    case newestFirst = "newest"
    case oldestFirst = "oldest"
    case unreadFirst = "unread"
    case titleAZ = "title_az"
    case titleZA = "title_za"

    var label: String {
        switch self {
        case .newestFirst: return "Newest First"
        case .oldestFirst: return "Oldest First"
        case .unreadFirst: return "Unread First"
        case .titleAZ: return "Title A-Z"
        case .titleZA: return "Title Z-A"
        }
    }

    var iconName: String {
        switch self {
        case .newestFirst: return "arrow.down.circle"
        case .oldestFirst: return "arrow.up.circle"
        case .unreadFirst: return "envelope.badge"
        case .titleAZ: return "textformat.abc"
        case .titleZA: return "textformat.abc"
        }
    }
}

/// Response from grouped articles API
struct GroupedArticlesResponse: Codable, Sendable {
    let groupBy: String
    let groups: [ArticleGroupResponse]

    enum CodingKeys: String, CodingKey {
        case groupBy = "group_by"
        case groups
    }
}

/// Single group in grouped response
struct ArticleGroupResponse: Codable, Sendable {
    let key: String
    let label: String
    let articles: [Article]
}


// MARK: - Library (Standalone Items)

/// Content type for library items
enum LibraryContentType: String, Codable, CaseIterable, Sendable {
    case url = "url"
    case pdf = "pdf"
    case docx = "docx"
    case txt = "txt"
    case md = "md"
    case html = "html"

    var label: String {
        switch self {
        case .url: return "URL"
        case .pdf: return "PDF"
        case .docx: return "Document"
        case .txt: return "Text"
        case .md: return "Markdown"
        case .html: return "HTML"
        }
    }

    var iconName: String {
        switch self {
        case .url: return "link"
        case .pdf: return "doc.richtext"
        case .docx: return "doc.text"
        case .txt: return "doc.plaintext"
        case .md: return "text.quote"
        case .html: return "chevron.left.forwardslash.chevron.right"
        }
    }
}

/// Library item for list view (matches StandaloneItemResponse from API)
struct LibraryItem: Identifiable, Codable, Hashable, Sendable {
    let id: Int
    let url: URL
    let title: String
    let summaryShort: String?
    var isRead: Bool
    var isBookmarked: Bool
    let contentType: String?
    let fileName: String?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case url
        case title
        case summaryShort = "summary_short"
        case isRead = "is_read"
        case isBookmarked = "is_bookmarked"
        case contentType = "content_type"
        case fileName = "file_name"
        case createdAt = "created_at"
    }

    /// Parsed content type enum
    var type: LibraryContentType {
        guard let contentType = contentType else { return .url }
        return LibraryContentType(rawValue: contentType) ?? .url
    }

    /// Display name - use filename for uploads, title for URLs
    var displayName: String {
        fileName ?? title
    }

    /// Human-readable time since created
    var timeAgo: String {
        formatTimeAgo(createdAt)
    }

    private func formatTimeAgo(_ date: Date) -> String {
        let now = Date()
        let interval = now.timeIntervalSince(date)

        if interval < 60 {
            return "Just now"
        } else if interval < 3600 {
            let minutes = Int(interval / 60)
            return "\(minutes)m ago"
        } else if interval < 86400 {
            let hours = Int(interval / 3600)
            return "\(hours)h ago"
        } else if interval < 604800 {
            let days = Int(interval / 86400)
            return "\(days)d ago"
        } else {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
            return formatter.string(from: date)
        }
    }
}

/// Library item with full content for detail view (matches StandaloneItemDetailResponse from API)
struct LibraryItemDetail: Identifiable, Codable, Sendable {
    let id: Int
    let url: URL
    let title: String
    let content: String?
    let summaryShort: String?
    let summaryFull: String?
    let keyPoints: [String]?
    var isRead: Bool
    var isBookmarked: Bool
    let contentType: String?
    let fileName: String?
    let createdAt: Date

    // Related links from Exa neural search
    let relatedLinks: [RelatedLink]?
    let relatedLinksError: String?

    // Why the last summarization attempt failed; nil once one succeeds.
    var summaryError: String? = nil

    // ISO8601 timestamp of when this item was sent to Composer; nil if not promoted.
    var promotedToComposer: String?

    // True when the URL already existed in the database and was bookmarked rather than added fresh
    let alreadyExisted: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case url
        case title
        case content
        case summaryShort = "summary_short"
        case summaryFull = "summary_full"
        case keyPoints = "key_points"
        case isRead = "is_read"
        case isBookmarked = "is_bookmarked"
        case contentType = "content_type"
        case fileName = "file_name"
        case createdAt = "created_at"
        case relatedLinks = "related_links"
        case relatedLinksError = "related_links_error"
        case summaryError = "summary_error"
        case promotedToComposer = "promoted_to_composer"
        case alreadyExisted = "already_existed"
    }

    /// Parsed content type enum
    var type: LibraryContentType {
        guard let contentType = contentType else { return .url }
        return LibraryContentType(rawValue: contentType) ?? .url
    }

    /// Display name - use filename for uploads, title for URLs
    var displayName: String {
        fileName ?? title
    }
}

/// Response from library list API
struct LibraryListResponse: Codable, Sendable {
    let items: [LibraryItem]
    let total: Int
}

/// Library statistics
struct LibraryStats: Codable, Sendable {
    let totalItems: Int
    let byType: [String: Int]

    enum CodingKeys: String, CodingKey {
        case totalItems = "total_items"
        case byType = "by_type"
    }
}


// MARK: - Article Chat

/// A chat message for an article
struct ChatMessage: Identifiable, Codable, Sendable {
    let id: Int
    let role: String  // "user" or "assistant"
    let content: String
    let modelUsed: String?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case role
        case content
        case modelUsed = "model_used"
        case createdAt = "created_at"
    }

    var isUser: Bool { role == "user" }
    var isAssistant: Bool { role == "assistant" }

    /// Format time for display
    var timeDisplay: String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter.string(from: createdAt)
    }
}

/// Response from chat history API
struct ChatHistoryResponse: Codable, Sendable {
    let articleId: Int
    let messages: [ChatMessage]
    let hasChat: Bool

    enum CodingKeys: String, CodingKey {
        case articleId = "article_id"
        case messages
        case hasChat = "has_chat"
    }
}

/// Response from clear chat API
struct ClearChatResponse: Codable, Sendable {
    let success: Bool
    let deleted: Bool
    let message: String
}
