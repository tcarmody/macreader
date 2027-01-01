#if os(macOS)
import SwiftUI
import DPUI

/// A story's lead image at row size, loaded from the publisher. Decorative: it
/// takes no room until it has loaded, and none at all if it fails.
struct StoryThumbnail: View {
    let url: URL
    var height: CGFloat = 48

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: height * 4 / 3, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.separator, lineWidth: 0.5))
            } else {
                // A definite size while loading and on failure. Left to
                // itself, the empty AsyncImage is as wide as the row will
                // give it and squeezes the headline to a sliver.
                Color.clear.frame(width: 0, height: 0)
            }
        }
        .fixedSize()
        .accessibilityHidden(true)
    }
}

/// A row's headline in the type theme's face, at the pane's text size.
private struct RowHeadlineFont: ViewModifier {
    @Environment(\.paneFontScale) private var scale
    /// Nil under Advanced typefaces: the system headline, as before themes.
    let theme: TypeTheme?
    let isRead: Bool

    /// A row's headline is small and repeated down the column, so it sits a
    /// step lighter than an article's title: at most bold unread, at most
    /// medium once read.
    static func rowWeight(theme: TypeTheme, isRead: Bool) -> Font.Weight {
        let css = isRead ? min(theme.readHeadlineCSSWeight, 500) : min(theme.headlineCSSWeight, 700)
        switch css {
        case ..<450: return .regular
        case ..<550: return .medium
        case ..<650: return .semibold
        default: return .bold
        }
    }

    @ViewBuilder func body(content: Content) -> some View {
        if let theme {
            content.font(theme.headlineFont(size: Font.TextStyle.headline.macPointSize * scale, read: isRead)
                .weight(Self.rowWeight(theme: theme, isRead: isRead)))
        } else {
            content.paneFont(.headline).fontWeight(isRead ? .regular : .semibold)
        }
    }
}

/// One layout and density policy for every item in the middle column.
struct ReaderRow: View {
    let title: String
    let source: String
    var sourceSymbol: String? = nil
    /// The publisher's site (or feed) address; its favicon leads the row.
    var faviconURL: URL? = nil
    /// The story's lead image, when it has one; it trails the row.
    var imageURL: URL? = nil
    let time: String
    let preview: String?
    let isRead: Bool
    let isBookmarked: Bool
    var isFeatured = false
    var hasSummary = false
    var hasRelated = false
    var hasChat = false
    var isInComposer = false
    @EnvironmentObject private var appState: AppState
    @State private var isPreviewPresented = false
    @State private var hoverTask: Task<Void, Never>?
    /// The row's laid-out width; decides whether a picture fits.
    @State private var rowWidth: CGFloat = 0

    /// Below this the time beside the headline and a 64-point picture would
    /// leave the headline a few letters a line (with the mark and favicon they
    /// take about 160 points), so the row restacks: the time moves down to the
    /// source line and the picture shrinks.
    static let minimumWidthForFullRow: CGFloat = 270
    /// Below this even the small picture crowds the headline out.
    static let minimumWidthForPicture: CGFloat = 150

    /// No taller than two headline lines, so the picture never sets the
    /// height of the headline line.
    static let restackedPictureHeight: CGFloat = 30

    private var hasPictureCandidate: Bool {
        imageURL != nil && appState.settings.listDensity != .compact
    }

    private var showsPicture: Bool {
        hasPictureCandidate && rowWidth >= Self.minimumWidthForPicture
    }

    /// The narrow-list layout of a row with a picture.
    private var isRestacked: Bool {
        showsPicture && rowWidth < Self.minimumWidthForFullRow
    }

    private var timeLabel: some View {
        Text(time)
            .paneFont(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .layoutPriority(1)
    }

    private var hoverPreviewAllowed: Bool {
        !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion &&
        !NSWorkspace.shared.isVoiceOverEnabled &&
        preview?.isEmpty == false
    }

    private var highlightedTitle: AttributedString {
        var result = AttributedString(title)
        let query = appState.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= AppState.minSearchQueryLength else { return result }
        var remaining = result.startIndex..<result.endIndex
        while let range = result[remaining].range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) {
            result[range].underlineStyle = .single
            remaining = range.upperBound..<result.endIndex
        }
        return result
    }

    var body: some View {
        // Three columns, as Mail and NetNewsWire set a row: unread mark,
        // the publisher's favicon, then the text with the date at the
        // trailing edge of the title line.
        HStack(alignment: .top, spacing: 6) {
            Circle()
                .fill(isRead ? Color.clear : Color.accentColor)
                .frame(width: 7, height: 7)
                .frame(width: 10, height: 18)
                .accessibilityHidden(true)
            Group {
                if let faviconURL {
                    FaviconView(url: faviconURL, size: 16)
                } else {
                    Image(systemName: sourceSymbol ?? "doc.text")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 16, height: 18)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: appState.settings.listDensity == .compact ? 2 : 4) {
                // Restacked, the small picture sits beside the headline only,
                // so the source line and the preview below keep the full width
                // (the marks and the time don't fit beside a picture).
                HStack(alignment: isRestacked ? .top : .firstTextBaseline, spacing: 8) {
                    Text(highlightedTitle)
                        .modifier(RowHeadlineFont(theme: appState.settings.headlineTheme, isRead: isRead))
                        .foregroundStyle(isRead ? .secondary : .primary)
                        .lineLimit(appState.settings.listDensity == .compact ? 1 : 2)
                        // Never the line that gives way if the row is a point short.
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if let imageURL, isRestacked {
                        StoryThumbnail(url: imageURL, height: Self.restackedPictureHeight)
                    } else {
                        timeLabel
                    }
                }
                // The same height before and after the row learns its width:
                // the list does not measure a row again when it restacks, and
                // a taller headline line would cost the headline its second line.
                .frame(minHeight: hasPictureCandidate ? Self.restackedPictureHeight : nil, alignment: .top)
                HStack(spacing: 4) {
                    Text(source).lineLimit(1)
                    Spacer(minLength: 4)
                    if isFeatured { Image(systemName: "star.fill").help("Featured") }
                    if isBookmarked { Image(systemName: "bookmark.fill").help("Bookmarked") }
                    if hasSummary { Image(systemName: FeatureSymbol.summarize).help("Summary available") }
                    if hasRelated { Image(systemName: "link").help("Related articles available") }
                    if hasChat { Image(systemName: "bubble.left").help("Has an Ask conversation") }
                    if isInComposer { Image(systemName: "paperplane").help("In Composer") }
                    if isRestacked {
                        timeLabel.fixedSize()
                    } else if hasPictureCandidate {
                        // Holds the line at the height it has with the time
                        // on it, so restacking doesn't change the row's height.
                        timeLabel.frame(width: 0).hidden()
                    }
                }
                .paneFont(.caption)
                .foregroundStyle(.secondary)
                if appState.settings.listDensity.showSummaryPreview, let preview, !preview.isEmpty {
                    Text(preview.smartQuotes)
                        .paneFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(appState.settings.listDensity == .spacious ? 3 : 2)
                }
            }
            // The text takes the row's width first; the picture keeps its own.
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
            // Compact rows are one line of text; a picture would double them.
            if let imageURL, showsPicture, !isRestacked {
                StoryThumbnail(url: imageURL, height: appState.settings.listDensity == .spacious ? 60 : 48)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
        .padding(.vertical, appState.settings.listDensity.verticalPadding)
        .contentShape(Rectangle())
        .onHover { hovering in
            hoverTask?.cancel()
            guard hoverPreviewAllowed else {
                isPreviewPresented = false
                return
            }
            if hovering {
                hoverTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    guard !Task.isCancelled else { return }
                    isPreviewPresented = true
                }
            } else {
                isPreviewPresented = false
            }
        }
        .popover(isPresented: $isPreviewPresented, arrowEdge: .leading) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).paneFont(.headline).lineLimit(3)
                Text(preview ?? "").font(.body).foregroundStyle(.secondary)
                Text("Select the item to open the full reader.")
                    .paneFont(.caption).foregroundStyle(.tertiary)
            }
            .padding(14)
            .frame(width: 320, alignment: .leading)
            .textSelection(.enabled)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Preview: \(title). \(preview ?? "")")
        }
        .onDisappear {
            hoverTask?.cancel()
            isPreviewPresented = false
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, source, time, isRead ? "Read" : "Unread",
                             isBookmarked ? "Bookmarked" : nil, isFeatured ? "Featured" : nil,
                             hasSummary ? "Summary available" : nil, hasRelated ? "Related articles available" : nil,
                             hasChat ? "Has an Ask conversation" : nil,
                             isInComposer ? "In Composer" : nil].compactMap { $0 }.joined(separator: ", "))
    }
}
#endif
