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

    @State private var height: CGFloat = 200
    @State private var loadedID: String?

    var body: some View {
        MobileHTMLView(html: html,
                       height: $height,
                       fontSize: appState.settings.articleFontSize.bodyFontSize,
                       lineHeight: appState.settings.articleLineSpacing.multiplier,
                       fontFamily: appState.settings.contentTypeface.cssFontFamily,
                       theme: appState.settings.articleTheme,
                       accessibilityContrast: contrast == .increased,
                       reduceTransparency: reduceTransparency,
                       onLoaded: { loadedID = itemID })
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

/// The summary and key points, on the theme's quieter surface.
struct MobileSummaryCard: View {
    let text: String?
    let keyPoints: [String]
    let theme: ArticleTheme

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack(spacing: Spacing.small) {
                Text("Summary")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text("Generated")
                    .font(.caption)
                    .foregroundStyle(theme.palette.secondaryTextColor)
            }
            if let text {
                Text(text)
                    .font(.body)
            }
            if !keyPoints.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    ForEach(keyPoints, id: \.self) { point in
                        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                            Text("•").accessibilityHidden(true)
                            Text(point)
                        }
                    }
                }
                .font(.callout)
            }
        }
        .foregroundStyle(theme.palette.textColor)
        .padding(Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.palette.chromeBackground, in: RoundedRectangle(cornerRadius: 12))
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
