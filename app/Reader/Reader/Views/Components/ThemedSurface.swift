#if os(macOS)
import SwiftUI
import DPUI

/// Where a themed surface sits, so the theme can paint it the way Composer
/// does (datapoints-common docs/UI-LANGUAGE.md, D6): the reader was always
/// themed; the list and the bars around the reader now follow it too.
enum ThemeSurfaceRole {
    /// The middle column's list.
    case list
    /// Bars around the reading surface: section picker, status bar.
    case chrome
}

extension View {
    /// Paints this view for `theme` in `role`. Auto keeps the system look,
    /// so nothing changes for anyone who hasn't picked a theme.
    func themedSurface(_ role: ThemeSurfaceRole, theme: ArticleTheme) -> some View {
        modifier(ThemedSurface(role: role, theme: theme))
    }
}

private struct ThemedSurface: ViewModifier {
    @Environment(\.colorScheme) private var systemScheme
    let role: ThemeSurfaceRole
    let theme: ArticleTheme

    func body(content: Content) -> some View {
        if theme == .auto {
            switch role {
            case .list: content
            case .chrome: content.background(.bar)
            }
        } else {
            switch role {
            case .list:
                content
                    .scrollContentBackground(.hidden)
                    .background(theme.backgroundColor)
                    .environment(\.colorScheme, theme.preferredColorScheme ?? systemScheme)
            case .chrome:
                content
                    .background(theme.chromeBackground)
                    .environment(\.colorScheme, theme.preferredColorScheme ?? systemScheme)
            }
        }
    }
}
#endif
