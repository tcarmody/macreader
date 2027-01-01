#if os(iOS)
import SwiftUI
import DPUI

/// A list row's headline in the type theme's face, sized with Dynamic Type.
/// With no theme (Advanced typefaces) it is the system headline, as before.
///
/// The theme fonts here are already at a size scaled for Dynamic Type
/// (`@ScaledMetric`), and a bundled face scales itself a second time, so each
/// is pinned with `themeSized()`.
struct MobileRowHeadlineFont: ViewModifier {
    let theme: TypeTheme?
    let isRead: Bool
    @ScaledMetric(relativeTo: .headline) private var size: CGFloat = 17

    @ViewBuilder func body(content: Content) -> some View {
        if let theme {
            content.font(theme.headlineFont(size: size, read: isRead)
                .weight(theme.rowHeadlineWeight(isRead: isRead)))
                .themeSized()
        } else {
            content.font(.headline).fontWeight(isRead ? .regular : .semibold)
        }
    }
}

extension View {
    /// For text whose font size was already scaled by `@ScaledMetric`: stops
    /// a custom font from scaling with Dynamic Type once more.
    func themeSized() -> some View {
        dynamicTypeSize(.large)
    }
}

/// An article's or Library item's title in the type theme's headline face.
struct MobileTitleFont: ViewModifier {
    let theme: TypeTheme?
    @ScaledMetric(relativeTo: .title2) private var size: CGFloat = 24

    @ViewBuilder func body(content: Content) -> some View {
        if let theme {
            content.font(theme.headlineFont(size: size)).themeSized()
        } else {
            content.font(.title2.bold())
        }
    }
}

/// A story's lead image at row size, loaded from the publisher. Decorative: it
/// takes no room until it has loaded, and none at all if it fails.
struct MobileStoryThumbnail: View {
    let url: URL
    @ScaledMetric(relativeTo: .headline) private var height: CGFloat = 54

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: height * 4 / 3, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator, lineWidth: 0.5))
            } else {
                Color.clear.frame(width: 0, height: 0)
            }
        }
        .fixedSize()
        .accessibilityHidden(true)
    }
}

/// The line above the article list: the day, how much is unread, and what it
/// is mostly about.
struct MobileBriefingLine: View {
    let briefing: Briefing
    /// Nil under Advanced typefaces: the system font.
    let theme: TypeTheme?
    @ScaledMetric(relativeTo: .title3) private var daySize: CGFloat = 20

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            if let theme {
                Text(briefing.day).font(theme.headlineFont(size: daySize)).themeSized()
            } else {
                Text(briefing.day).font(.title3.bold())
            }
            Text([briefing.count, briefing.topics].compactMap { $0 }.joined(separator: " \u{00B7} "))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Spacing.xsmall)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(briefing.spoken)
        .accessibilityAddTraits(.isHeader)
    }
}
#endif
