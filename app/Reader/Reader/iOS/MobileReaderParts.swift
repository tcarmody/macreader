#if os(iOS)
import SwiftUI
import DPUI

/// The article's text: the web view, with a progress indicator until the
/// page has loaded. Shared by the feed reader and the Library reader.
struct MobileArticleBody: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// Identifies the item, so a new one starts hidden until it loads.
    let itemID: String
    let html: String
    /// The reader's scroll view, for the outline's jumps.
    let scrollProxy: ScrollViewProxy
    /// Where the reader is in the article, for the strip under the bar.
    @Binding var reading: ArticleReading

    @State private var height: CGFloat = 200
    @State private var loadedID: String?

    var body: some View {
        let palette = appState.settings.articleTheme.palette
        // The bar and the reading strip cover the top of the scroll view.
        OutlinedArticle(html: html,
                        scrollTo: { id in scrollProxy.scrollTo(id, anchor: .top) },
                        textColor: palette.textColor, secondaryColor: palette.secondaryTextColor,
                        topAllowance: 150, spacing: Spacing.large,
                        reading: $reading) { html, onHeadingTops in
            page(html: html, onHeadingTops: onHeadingTops)
        }
    }

    private func page(html: String, onHeadingTops: @escaping ([CGFloat]) -> Void) -> some View {
        MobileHTMLView(html: html,
                       height: $height,
                       fontSize: appState.settings.articleFontSize.bodyFontSize * appState.settings.articleTextScale,
                       lineHeight: appState.settings.articleLineSpacing.multiplier,
                       fontFamily: appState.settings.articleTextCSSFontFamily,
                       headlineTheme: appState.settings.headlineTheme,
                       theme: appState.settings.articleTheme,
                       accessibilityContrast: contrast == .increased,
                       reduceTransparency: reduceTransparency,
                       onLoaded: { loadedID = itemID },
                       onHeadingTops: onHeadingTops)
            .frame(height: height)
            .opacity(loadedID == itemID ? 1 : 0)
            .overlay(alignment: .top) {
                if loadedID != itemID {
                    ProgressView()
                        .padding(.top, Spacing.large)
                        .accessibilityLabel("Loading article")
                }
            }
    }
}

/// "At a glance": the one-line summary and the first key points, on the
/// theme's quieter surface with an accent rule. Full Summary opens the rest
/// in place.
struct MobileSummaryCard: View {
    /// The one-line summary, if there is one.
    var short: String? = nil
    /// The full summary.
    let text: String?
    let keyPoints: [String]
    var readTime: String? = nil
    let theme: ArticleTheme
    /// Called after Show Less, so the screen can bring the panel back into
    /// view: the text below it has just moved up by the summary's height.
    var onCollapse: (() -> Void)? = nil

    @State private var showsAll = false

    /// How many key points show before Full Summary is opened.
    private static let glanceCount = 3

    private var opening: String? {
        if let short, !short.isEmpty { return short }
        return text
    }

    /// True when Full Summary has more to show than the glance does.
    private var hasMore: Bool {
        let fullDiffers = text.map { !$0.isEmpty && $0 != opening } ?? false
        return fullDiffers || keyPoints.count > Self.glanceCount
    }

    private var shownPoints: [String] {
        showsAll ? keyPoints : Array(keyPoints.prefix(Self.glanceCount))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack(spacing: Spacing.small) {
                Text("AT A GLANCE")
                    .font(.caption.weight(.semibold))
                    .tracking(0.8)
                    .accessibilityLabel("At a glance")
                    .accessibilityAddTraits(.isHeader)
                Text("Generated")
                    .font(.caption)
                    .foregroundStyle(theme.palette.secondaryTextColor)
                Spacer(minLength: Spacing.small)
                if let readTime {
                    Text(readTime)
                        .font(.caption)
                        .foregroundStyle(theme.palette.secondaryTextColor)
                }
            }
            if let line = showsAll ? (text ?? opening) : opening, !line.isEmpty {
                Text(line.smartQuotes)
                    .font(showsAll ? .body : .body.weight(.medium))
                    .lineSpacing(3)
            }
            if !shownPoints.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    ForEach(shownPoints, id: \.self) { point in
                        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                            Text("\u{2022}")
                                .foregroundStyle(theme.palette.secondaryTextColor)
                                .accessibilityHidden(true)
                            Text(point.smartQuotes)
                                .lineSpacing(2)
                        }
                    }
                }
                .font(.callout)
            }
            if hasMore {
                Button(showsAll ? "Show Less" : "Full Summary") {
                    withAnimation { showsAll.toggle() }
                    if !showsAll { onCollapse?() }
                }
                .font(.callout)
                // The panel's text color would otherwise win over a tint.
                .foregroundStyle(theme.palette.accentColor)
            }
        }
        .foregroundStyle(theme.palette.textColor)
        .padding(Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.palette.chromeBackground, in: RoundedRectangle(cornerRadius: 12))
        .overlay(alignment: .leading) {
            // An accent rule down the leading edge; the heading says what
            // the panel is, so the color carries no meaning of its own.
            UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: 12)
                .fill(theme.palette.accentColor)
                .frame(width: 3)
                .accessibilityHidden(true)
        }
    }
}

/// Shown in the summary's place when an item has none yet.
struct MobileSummaryPrompt: View {
    let isWorking: Bool
    let isDisabled: Bool
    let theme: ArticleTheme
    let generate: () -> Void

    var body: some View {
        HStack(spacing: Spacing.medium) {
            if isWorking {
                ProgressView()
                Text("Generating summary…")
            } else {
                Button("Generate Summary", action: generate)
                    .disabled(isDisabled)
                    // The panel's text color would otherwise win over a tint.
                    .foregroundStyle(isDisabled ? theme.palette.secondaryTextColor : theme.palette.accentColor)
            }
            Spacer(minLength: 0)
        }
        .font(.callout)
        .foregroundStyle(theme.palette.textColor)
        .padding(Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.palette.chromeBackground, in: RoundedRectangle(cornerRadius: 12))
    }
}
#endif
