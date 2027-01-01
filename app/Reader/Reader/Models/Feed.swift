import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI
import UniformTypeIdentifiers
import DPUI

/// Feed model (matches FeedResponse from API)
struct Feed: Identifiable, Codable, Hashable, Sendable {
    let id: Int
    let url: URL
    var name: String
    var category: String?
    var unreadCount: Int
    let lastFetched: Date?
    let fetchError: String?
    /// Whether the feed is published to non-admin web users (allowlist). Admins always see all feeds.
    var isPublic: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case url
        case name
        case category
        case unreadCount = "unread_count"
        case lastFetched = "last_fetched"
        case fetchError = "fetch_error"
        case isPublic = "is_public"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        url = try c.decode(URL.self, forKey: .url)
        name = try c.decode(String.self, forKey: .name)
        category = try c.decodeIfPresent(String.self, forKey: .category)
        unreadCount = try c.decodeIfPresent(Int.self, forKey: .unreadCount) ?? 0
        lastFetched = try c.decodeIfPresent(Date.self, forKey: .lastFetched)
        fetchError = try c.decodeIfPresent(String.self, forKey: .fetchError)
        // Defensive: older cached feeds may predate this field.
        isPublic = try c.decodeIfPresent(Bool.self, forKey: .isPublic) ?? false
    }

    /// Whether this is a local feed (Library or Newsletters) that doesn't need HTTP fetching
    var isLocalFeed: Bool {
        let scheme = url.scheme?.lowercased() ?? ""
        return scheme == "local" || scheme == "file" || scheme == "newsletter"
    }

    /// Health status of the feed based on fetch history
    var healthStatus: FeedHealthStatus {
        // Local feeds (Library, Newsletters) don't need HTTP refresh, so always show as healthy
        if isLocalFeed {
            return .healthy
        }
        if let error = fetchError, !error.isEmpty {
            return .error(error)
        }
        guard let lastFetch = lastFetched else {
            return .neverFetched
        }
        let hoursSinceLastFetch = Date().timeIntervalSince(lastFetch) / 3600
        if hoursSinceLastFetch > 48 {
            return .stale
        }
        return .healthy
    }
}

/// Health status for a feed
enum FeedHealthStatus: Equatable {
    case healthy
    case stale  // Not updated in 48+ hours
    case error(String)
    case neverFetched

    var iconName: String {
        switch self {
        case .healthy: return "checkmark.circle.fill"
        case .stale: return "exclamationmark.triangle.fill"
        case .error: return "xmark.circle.fill"
        case .neverFetched: return "questionmark.circle.fill"
        }
    }

    var color: String {
        switch self {
        case .healthy: return "green"
        case .stale: return "yellow"
        case .error: return "red"
        case .neverFetched: return "gray"
        }
    }

    var description: String {
        switch self {
        case .healthy: return "Healthy"
        case .stale: return "Stale (not updated in 48+ hours)"
        case .error(let msg): return "Error: \(msg)"
        case .neverFetched: return "Never fetched"
        }
    }
}

// MARK: - Drag and Drop Support

/// Custom UTType for feed drag and drop
extension UTType {
    static let feedTransfer = UTType(importedAs: "com.datapointsai.feed-transfer")
}

/// Transferable data for dragging feeds between categories
struct FeedTransfer: Codable, Transferable {
    let feedIds: [Int]

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .feedTransfer)
    }
}

/// Filter options for article list
enum ArticleFilter: Hashable, Codable {
    case library
    case all
    case unread
    case today
    case bookmarked
    case featured
    case summarized
    case unsummarized
    case feed(Int)
    case topic(String, [Int])       // label, articleIds
    case savedSearch(Int, String)   // id, query

    // Custom coding for the associated value cases
    private enum CodingKeys: String, CodingKey {
        case type, feedId, topicLabel, articleIds, savedSearchId, savedSearchQuery
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "library": self = .library
        case "all": self = .all
        case "unread": self = .unread
        case "today": self = .today
        case "bookmarked": self = .bookmarked
        case "featured": self = .featured
        case "summarized": self = .summarized
        case "unsummarized": self = .unsummarized
        case "feed":
            let feedId = try container.decode(Int.self, forKey: .feedId)
            self = .feed(feedId)
        case "topic":
            let label = try container.decode(String.self, forKey: .topicLabel)
            let ids = try container.decode([Int].self, forKey: .articleIds)
            self = .topic(label, ids)
        case "savedSearch":
            let id = try container.decode(Int.self, forKey: .savedSearchId)
            let query = try container.decode(String.self, forKey: .savedSearchQuery)
            self = .savedSearch(id, query)
        default: self = .all
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .library: try container.encode("library", forKey: .type)
        case .all: try container.encode("all", forKey: .type)
        case .unread: try container.encode("unread", forKey: .type)
        case .today: try container.encode("today", forKey: .type)
        case .bookmarked: try container.encode("bookmarked", forKey: .type)
        case .featured: try container.encode("featured", forKey: .type)
        case .summarized: try container.encode("summarized", forKey: .type)
        case .unsummarized: try container.encode("unsummarized", forKey: .type)
        case .feed(let feedId):
            try container.encode("feed", forKey: .type)
            try container.encode(feedId, forKey: .feedId)
        case .topic(let label, let ids):
            try container.encode("topic", forKey: .type)
            try container.encode(label, forKey: .topicLabel)
            try container.encode(ids, forKey: .articleIds)
        case .savedSearch(let id, let query):
            try container.encode("savedSearch", forKey: .type)
            try container.encode(id, forKey: .savedSearchId)
            try container.encode(query, forKey: .savedSearchQuery)
        }
    }

    /// True when moving from this filter to `next` should empty the search
    /// field: opening a pinned search fills it, and text left behind would make
    /// the next filter look like search results. Text the user typed over it stays.
    func leavesSearchText(_ text: String, movingTo next: ArticleFilter) -> Bool {
        guard case .savedSearch(_, let query) = self else { return false }
        if case .savedSearch = next { return false }
        return text.trimmingCharacters(in: .whitespacesAndNewlines) == query
    }

    var displayName: String {
        switch self {
        case .library: return "Library"
        case .all: return "All Articles"
        case .unread: return "Unread"
        case .today: return "Today"
        case .bookmarked: return "Saved"
        case .featured: return "Featured"
        case .summarized: return "Summarized"
        case .unsummarized: return "Unsummarized"
        case .feed: return "Feed"
        case .topic(let label, _): return label
        case .savedSearch(_, let query): return query
        }
    }

    var systemImage: String {
        switch self {
        case .library: return "books.vertical"
        case .all: return "tray.full"
        case .unread: return "circle.fill"
        case .today: return "sun.max.fill"
        case .bookmarked: return "bookmark.fill"
        case .featured: return "star.fill"
        case .summarized: return FeatureSymbol.summarize
        case .unsummarized: return FeatureSymbol.unsummarized
        case .feed: return "dot.radiowaves.up.forward"
        case .topic: return "tag.fill"
        case .savedSearch: return "pin.fill"
        }
    }
}

/// LLM provider options
enum LLMProvider: String, Codable, CaseIterable, Sendable {
    case anthropic = "anthropic"
    case openai = "openai"
    case google = "google"

    var label: String {
        switch self {
        case .anthropic: return "Anthropic Claude"
        case .openai: return "OpenAI GPT"
        case .google: return "Google Gemini"
        }
    }

    var description: String {
        switch self {
        case .anthropic: return "Claude models with prompt caching for lower costs"
        case .openai: return "GPT models from OpenAI"
        case .google: return "Gemini models with large context windows"
        }
    }

    /// Available model tiers for this provider
    var modelOptions: [(value: String, label: String, description: String)] {
        switch self {
        case .anthropic:
            return [
                ("haiku", "Haiku (Faster)", "Fast and cost-effective for simple articles"),
                ("sonnet", "Sonnet (Smarter)", "Better quality for complex content")
            ]
        case .openai:
            return [
                ("fast", "GPT-5.2 Mini (Faster)", "Fast and cost-effective"),
                ("standard", "GPT-5.2 (Smarter)", "Higher quality summaries")
            ]
        case .google:
            return [
                ("hydrogen", "Gemini 4 Hydrogen (Faster)", "Fast and efficient, lowest cost"),
                ("argon", "Gemini 4 Argon (Balanced)", "Efficient reasoning for most articles"),
                ("carbon", "Gemini 4 Carbon (Smarter)", "Google's strongest model, slower and costlier")
            ]
        }
    }
}

/// Application settings (matches SettingsResponse from API)
struct AppSettings: Codable, Sendable {
    var refreshIntervalMinutes: Int
    var autoSummarize: Bool
    var markReadOnOpen: Bool
    var defaultModel: String
    var llmProvider: LLMProvider

    // Client-side only settings (not synced with backend)
    var notificationsEnabled: Bool = true
    var hideDuplicates: Bool = false  // Hide duplicate articles across feeds

    // Auto-archive settings (client-side only)
    var autoArchiveEnabled: Bool = false
    var autoArchiveDays: Int = 30
    var archiveKeepBookmarked: Bool = true
    var archiveKeepUnread: Bool = false

    // Appearance settings (client-side only)
    var articleFontSize: ArticleFontSize = .medium
    var articleLineSpacing: ArticleLineSpacing = .normal
    var listDensity: ListDensity = .comfortable
    var appTypeface: AppTypeface = .system
    var contentTypeface: ContentTypeface = .theme
    /// The pairing of headline and article-text faces (DPUI).
    var typeTheme: TypeTheme = .default
    var articleTheme: ArticleTheme = .auto

    // Reader mode settings (client-side only, defaults to larger/more relaxed)
    var readerModeFontSize: ArticleFontSize = .large
    var readerModeLineSpacing: ArticleLineSpacing = .relaxed

    enum CodingKeys: String, CodingKey {
        case refreshIntervalMinutes = "refresh_interval_minutes"
        case autoSummarize = "auto_summarize"
        case markReadOnOpen = "mark_read_on_open"
        case defaultModel = "default_model"
        case llmProvider = "llm_provider"
        // Client-side settings are not sent to/from API
    }

    static let `default` = AppSettings(
        refreshIntervalMinutes: 30,
        autoSummarize: false,
        markReadOnOpen: true,
        defaultModel: "haiku",
        llmProvider: .anthropic,
        notificationsEnabled: true,
        hideDuplicates: false,
        autoArchiveEnabled: false,
        autoArchiveDays: 30,
        archiveKeepBookmarked: true,
        archiveKeepUnread: false,
        articleFontSize: .medium,
        articleLineSpacing: .normal,
        listDensity: .comfortable,
        appTypeface: .system,
        contentTypeface: .theme,
        typeTheme: .default,
        articleTheme: .auto,
        readerModeFontSize: .large,
        readerModeLineSpacing: .relaxed
    )
}

extension AppSettings {
    /// The content typeface to start with, from what was saved. Before type
    /// themes the default was the system font, so a saved "system" from then
    /// (no type theme saved yet) moves to the theme's face; any other choice
    /// was the person's own and stays.
    static func contentTypeface(stored: String?, hasTypeTheme: Bool) -> ContentTypeface {
        guard let stored, let face = ContentTypeface(rawValue: stored) else { return .theme }
        if face == .system && !hasTypeTheme { return .theme }
        return face
    }

    /// The CSS font-family list for article text: the type theme's, unless
    /// a content typeface was chosen over it.
    var articleTextCSSFontFamily: String {
        contentTypeface == .theme ? typeTheme.textCSSFontFamily : contentTypeface.cssFontFamily
    }

    /// How much larger than the chosen size article text is set, so the
    /// theme's face reads at the size of the system one.
    var articleTextScale: CGFloat {
        contentTypeface == .theme ? typeTheme.textScale : 1
    }

    /// These settings with the server-side fields taken from `server`.
    ///
    /// The API only knows the fields in `CodingKeys`, so a decoded response
    /// carries defaults for everything kept on this Mac (font sizes, theme,
    /// typefaces, archive rules). Assigning it whole reset those every time
    /// the app refreshed.
    func adoptingServerFields(from server: AppSettings) -> AppSettings {
        var merged = self
        merged.refreshIntervalMinutes = server.refreshIntervalMinutes
        merged.autoSummarize = server.autoSummarize
        merged.markReadOnOpen = server.markReadOnOpen
        merged.defaultModel = server.defaultModel
        merged.llmProvider = server.llmProvider
        return merged
    }
}

/// Font size options for article content
enum ArticleFontSize: String, Codable, CaseIterable, Sendable {
    case small = "small"
    case medium = "medium"
    case large = "large"
    case extraLarge = "extra_large"

    var label: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        case .extraLarge: return "Extra Large"
        }
    }

    var bodyFontSize: CGFloat {
        switch self {
        case .small: return 13
        case .medium: return 15
        case .large: return 17
        case .extraLarge: return 20
        }
    }

    var titleFontSize: CGFloat {
        switch self {
        case .small: return 18
        case .medium: return 22
        case .large: return 26
        case .extraLarge: return 30
        }
    }

    /// Returns the next larger font size, or nil if already at maximum
    var larger: ArticleFontSize? {
        switch self {
        case .small: return .medium
        case .medium: return .large
        case .large: return .extraLarge
        case .extraLarge: return nil
        }
    }

    /// Returns the next smaller font size, or nil if already at minimum
    var smaller: ArticleFontSize? {
        switch self {
        case .small: return nil
        case .medium: return .small
        case .large: return .medium
        case .extraLarge: return .large
        }
    }

    /// Whether a larger size is available
    var canIncrease: Bool { larger != nil }

    /// Whether a smaller size is available
    var canDecrease: Bool { smaller != nil }
}

/// Line spacing options for article content
enum ArticleLineSpacing: String, Codable, CaseIterable, Sendable {
    case compact = "compact"
    case normal = "normal"
    case relaxed = "relaxed"

    var label: String {
        switch self {
        case .compact: return "Compact"
        case .normal: return "Normal"
        case .relaxed: return "Relaxed"
        }
    }

    var multiplier: CGFloat {
        switch self {
        case .compact: return 1.2
        case .normal: return 1.5
        case .relaxed: return 1.8
        }
    }
}

// ListDensity lives in DPUI (datapoints-common), shared with Composer.

/// Typeface options for the application UI
enum AppTypeface: String, Codable, CaseIterable, Sendable {
    // Sans-serif
    case system = "system"
    case helveticaNeue = "helvetica_neue"
    case avenir = "avenir"
    case avenirNext = "avenir_next"
    case futura = "futura"
    case gillSans = "gill_sans"
    case optima = "optima"
    case verdana = "verdana"
    case trebuchet = "trebuchet"
    // Serif
    case newYork = "new_york"
    case georgia = "georgia"
    case palatino = "palatino"
    case charter = "charter"
    case iowan = "iowan"
    case baskerville = "baskerville"
    case didot = "didot"
    case bodoni = "bodoni"
    case garamond = "garamond"
    case hoefler = "hoefler"
    case cochin = "cochin"
    case bookman = "bookman"
    // Slab serif
    case rockwell = "rockwell"
    case clarendon = "clarendon"
    case americanTypewriter = "american_typewriter"
    // Monospace
    case sfMono = "sf_mono"
    case monaco = "monaco"
    case courier = "courier"
    // Bundled with DPUI (not shipped with macOS)
    case ebGaramond = "eb_garamond"
    case courierPrime = "courier_prime"

    var label: String {
        switch self {
        case .system: return "System (San Francisco)"
        case .helveticaNeue: return "Helvetica Neue"
        case .avenir: return "Avenir"
        case .avenirNext: return "Avenir Next"
        case .futura: return "Futura"
        case .gillSans: return "Gill Sans"
        case .optima: return "Optima"
        case .verdana: return "Verdana"
        case .trebuchet: return "Trebuchet MS"
        case .newYork: return "New York"
        case .georgia: return "Georgia"
        case .palatino: return "Palatino"
        case .charter: return "Charter"
        case .iowan: return "Iowan Old Style"
        case .baskerville: return "Baskerville"
        case .didot: return "Didot"
        case .bodoni: return "Bodoni 72"
        case .garamond: return "Apple Garamond"
        case .hoefler: return "Hoefler Text"
        case .cochin: return "Cochin"
        case .bookman: return "Bookman Old Style"
        case .rockwell: return "Rockwell"
        case .clarendon: return "Clarendon"
        case .americanTypewriter: return "American Typewriter"
        case .sfMono: return "SF Mono"
        case .monaco: return "Monaco"
        case .courier: return "Courier New"
        case .ebGaramond: return "EB Garamond"
        case .courierPrime: return "Courier Prime"
        }
    }

    /// Returns the SwiftUI Font.Design for system fonts, or nil for custom fonts
    var fontDesign: Font.Design? {
        switch self {
        case .system: return .default
        case .newYork: return .serif
        case .sfMono: return .monospaced
        default: return nil
        }
    }

    /// Returns the font family name for custom fonts
    var fontFamily: String? {
        switch self {
        case .system, .newYork, .sfMono: return nil
        case .helveticaNeue: return "Helvetica Neue"
        case .avenir: return "Avenir"
        case .avenirNext: return "Avenir Next"
        case .futura: return "Futura"
        case .gillSans: return "Gill Sans"
        case .optima: return "Optima"
        case .verdana: return "Verdana"
        case .trebuchet: return "Trebuchet MS"
        case .georgia: return "Georgia"
        case .palatino: return "Palatino"
        case .charter: return "Charter"
        case .iowan: return "Iowan Old Style"
        case .baskerville: return "Baskerville"
        case .didot: return "Didot"
        case .bodoni: return "Bodoni 72"
        case .garamond: return "Apple Garamond"
        case .hoefler: return "Hoefler Text"
        case .cochin: return "Cochin"
        case .bookman: return "Bookman Old Style"
        case .rockwell: return "Rockwell"
        case .clarendon: return "Clarendon"
        case .americanTypewriter: return "American Typewriter"
        case .monaco: return "Monaco"
        case .courier: return "Courier New"
        case .ebGaramond: return BundledFont.ebGaramond.family
        case .courierPrime: return BundledFont.courierPrime.family
        }
    }

    /// Creates a SwiftUI Font with this typeface
    func font(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        if let family = fontFamily, BundledFont.named(family) != nil {
            // Bundled faces are one family with real weights, not "-Bold" names.
            return Font.custom(family, size: size).weight(weight)
        } else if let family = fontFamily {
            // Use custom font family
            let weightSuffix: String
            switch weight {
            case .bold, .semibold, .heavy, .black:
                weightSuffix = "-Bold"
            case .light, .ultraLight, .thin:
                weightSuffix = "-Light"
            default:
                weightSuffix = ""
            }
            // Try the weighted variant first, fall back to base font
            #if os(macOS)
            if let _ = NSFont(name: family + weightSuffix, size: size) {
                return Font.custom(family + weightSuffix, size: size)
            }
            #endif
            return Font.custom(family, size: size)
        } else if let design = fontDesign {
            return Font.system(size: size, weight: weight, design: design)
        } else {
            return Font.system(size: size, weight: weight)
        }
    }
}

/// Typeface options for HTML content view
enum ContentTypeface: String, Codable, CaseIterable, Sendable {
    /// The article-text face of the chosen type theme (the default).
    case theme = "theme"
    // Sans-serif
    case system = "system"
    case helveticaNeue = "helvetica_neue"
    case avenir = "avenir"
    case avenirNext = "avenir_next"
    case futura = "futura"
    case gillSans = "gill_sans"
    case optima = "optima"
    case verdana = "verdana"
    case trebuchet = "trebuchet"
    // Serif
    case serif = "serif"
    case georgia = "georgia"
    case palatino = "palatino"
    case charter = "charter"
    case iowan = "iowan"
    case baskerville = "baskerville"
    case times = "times"
    case didot = "didot"
    case bodoni = "bodoni"
    case garamond = "garamond"
    case hoefler = "hoefler"
    case cochin = "cochin"
    case bookman = "bookman"
    // Slab serif
    case rockwell = "rockwell"
    case clarendon = "clarendon"
    case americanTypewriter = "american_typewriter"
    // Monospace
    case menlo = "menlo"
    case monaco = "monaco"
    case courier = "courier"
    // Bundled with DPUI (not shipped with macOS)
    case ebGaramond = "eb_garamond"
    case courierPrime = "courier_prime"
    case sfMono = "sf_mono"

    var label: String {
        switch self {
        case .theme: return "From the Typefaces Theme"
        case .system: return "System (San Francisco)"
        case .helveticaNeue: return "Helvetica Neue"
        case .avenir: return "Avenir"
        case .avenirNext: return "Avenir Next"
        case .futura: return "Futura"
        case .gillSans: return "Gill Sans"
        case .optima: return "Optima"
        case .verdana: return "Verdana"
        case .trebuchet: return "Trebuchet MS"
        case .serif: return "System Serif (New York)"
        case .georgia: return "Georgia"
        case .palatino: return "Palatino"
        case .charter: return "Charter"
        case .iowan: return "Iowan Old Style"
        case .baskerville: return "Baskerville"
        case .times: return "Times New Roman"
        case .didot: return "Didot"
        case .bodoni: return "Bodoni 72"
        case .garamond: return "Apple Garamond"
        case .hoefler: return "Hoefler Text"
        case .cochin: return "Cochin"
        case .bookman: return "Bookman Old Style"
        case .rockwell: return "Rockwell"
        case .clarendon: return "Clarendon"
        case .americanTypewriter: return "American Typewriter"
        case .menlo: return "Menlo"
        case .monaco: return "Monaco"
        case .courier: return "Courier New"
        case .ebGaramond: return "EB Garamond"
        case .courierPrime: return "Courier Prime"
        case .sfMono: return "SF Mono"
        }
    }

    /// Returns the CSS font-family value
    var cssFontFamily: String {
        switch self {
        case .theme:
            // Without a theme to ask, the default one's. Callers that know
            // the theme use `AppSettings.articleTextCSSFontFamily`.
            return TypeTheme.default.textCSSFontFamily
        case .system:
            return "-apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif"
        case .helveticaNeue:
            return "'Helvetica Neue', Helvetica, Arial, sans-serif"
        case .avenir:
            return "Avenir, 'Helvetica Neue', Helvetica, Arial, sans-serif"
        case .avenirNext:
            return "'Avenir Next', Avenir, 'Helvetica Neue', Helvetica, Arial, sans-serif"
        case .futura:
            return "Futura, 'Helvetica Neue', Arial, sans-serif"
        case .gillSans:
            return "'Gill Sans', 'Helvetica Neue', Arial, sans-serif"
        case .optima:
            return "Optima, 'Helvetica Neue', Arial, sans-serif"
        case .verdana:
            return "Verdana, Geneva, Arial, sans-serif"
        case .trebuchet:
            return "'Trebuchet MS', 'Helvetica Neue', Arial, sans-serif"
        case .serif:
            return "'New York', 'Iowan Old Style', Georgia, serif"
        case .georgia:
            return "Georgia, 'Times New Roman', serif"
        case .palatino:
            return "Palatino, 'Palatino Linotype', 'Book Antiqua', serif"
        case .charter:
            return "Charter, Georgia, serif"
        case .iowan:
            return "'Iowan Old Style', Georgia, serif"
        case .baskerville:
            return "Baskerville, 'Baskerville Old Face', Georgia, serif"
        case .times:
            return "'Times New Roman', Times, serif"
        case .didot:
            return "Didot, 'Bodoni MT', Georgia, serif"
        case .bodoni:
            return "'Bodoni 72', 'Bodoni MT', Didot, serif"
        case .garamond:
            return "'Apple Garamond', Garamond, 'Times New Roman', serif"
        case .hoefler:
            return "'Hoefler Text', Georgia, serif"
        case .cochin:
            return "Cochin, Georgia, serif"
        case .bookman:
            return "'Bookman Old Style', Georgia, serif"
        case .rockwell:
            return "Rockwell, Georgia, serif"
        case .clarendon:
            return "Clarendon, Georgia, serif"
        case .americanTypewriter:
            return "'American Typewriter', 'Courier New', Courier, monospace"
        case .menlo:
            return "Menlo, Monaco, 'SF Mono', 'Courier New', monospace"
        case .monaco:
            return "Monaco, Menlo, 'SF Mono', 'Courier New', monospace"
        case .courier:
            return "'Courier New', Courier, monospace"
        case .ebGaramond:
            return BundledFont.ebGaramond.cssFontFamily
        case .courierPrime:
            return BundledFont.courierPrime.cssFontFamily
        case .sfMono:
            return "'SF Mono', Menlo, Monaco, 'Courier New', monospace"
        }
    }
}

/// API health status
struct APIStatus: Codable, Sendable {
    let status: String
    let version: String
    let summarizationEnabled: Bool
    let provider: String?

    enum CodingKeys: String, CodingKey {
        case status
        case version
        case summarizationEnabled = "summarization_enabled"
        case provider
    }

    var isHealthy: Bool { status == "ok" }
}

/// Server health status for UI display
enum ServerHealthStatus: Equatable {
    case unknown
    case healthy(summarizationEnabled: Bool)
    case unhealthy(error: String)
    case checking

    var isHealthy: Bool {
        if case .healthy = self { return true }
        return false
    }

    var statusText: String {
        switch self {
        case .unknown: return "Unknown"
        case .healthy(let summarizationEnabled):
            return summarizationEnabled ? "Connected" : "Connected (no API key)"
        case .unhealthy(let error): return "Error: \(error)"
        case .checking: return "Checking..."
        }
    }

    var statusColor: String {
        switch self {
        case .healthy(let summarizationEnabled):
            return summarizationEnabled ? "green" : "yellow"
        case .unhealthy: return "red"
        case .unknown, .checking: return "gray"
        }
    }
}

/// Statistics from the API
struct Stats: Codable, Sendable {
    let totalFeeds: Int
    let totalUnread: Int
    let refreshInProgress: Bool

    enum CodingKeys: String, CodingKey {
        case totalFeeds = "total_feeds"
        case totalUnread = "total_unread"
        case refreshInProgress = "refresh_in_progress"
    }
}
