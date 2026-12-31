import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import DPUI

/// Article reading theme options
enum ArticleTheme: String, Codable, CaseIterable, Sendable {
    case auto = "auto"
    case manuscript = "manuscript"
    case noir = "noir"
    case ember = "ember"
    case forest = "forest"
    case ocean = "ocean"
    case midnight = "midnight"

    /// The shared palette (DPUI) this theme draws its colors from. Composer
    /// reads the same one, so the seven themes can't drift between the apps.
    var palette: ThemePalette { ThemePalette(rawValue: rawValue) ?? .auto }

    var preferredColorScheme: ColorScheme? { palette.colorScheme }
    var label: String { palette.label }
    var description: String { palette.description }

    /// CSS styles for the theme
    var cssStyles: String {
        switch self {
        case .auto:
            return """
                :root {
                    color-scheme: light dark;
                }
                @media (prefers-color-scheme: dark) {
                    body {
                        --bg-color: #1a1a1a;
                        --text-color: #e8e8e8;
                        --secondary-color: #999999;
                        --link-color: #6cb6ff;
                        --code-bg: rgba(255, 255, 255, 0.08);
                        --border-color: rgba(255, 255, 255, 0.12);
                        --blockquote-border: #4a4a4a;
                        --blockquote-color: #aaaaaa;
                    }
                }
                @media (prefers-color-scheme: light) {
                    body {
                        --bg-color: #faf9f7;
                        --text-color: #1a1a1a;
                        --secondary-color: #555555;
                        --link-color: #0055aa;
                        --code-bg: rgba(0, 0, 0, 0.04);
                        --border-color: rgba(0, 0, 0, 0.08);
                        --blockquote-border: #cccccc;
                        --blockquote-color: #666666;
                    }
                }
            """

        case .manuscript:
            // Warm, literary feel - like reading on aged paper
            return """
                :root { color-scheme: light; }
                body {
                    --bg-color: #f8f4e9;
                    --text-color: #2c2416;
                    --secondary-color: #5c5040;
                    --link-color: #8b4000;
                    --code-bg: rgba(60, 40, 20, 0.06);
                    --border-color: rgba(60, 40, 20, 0.15);
                    --blockquote-border: #c4a882;
                    --blockquote-color: #6b5d4d;
                }
            """

        case .noir:
            // Stark, dramatic - pure black with crisp white
            return """
                :root { color-scheme: dark; }
                body {
                    --bg-color: #000000;
                    --text-color: #ffffff;
                    --secondary-color: #888888;
                    --link-color: #ffffff;
                    --code-bg: rgba(255, 255, 255, 0.06);
                    --border-color: rgba(255, 255, 255, 0.2);
                    --blockquote-border: #555555;
                    --blockquote-color: #aaaaaa;
                }
            """

        case .ember:
            // Dark with warm accent colors - cozy fireplace feel
            return """
                :root { color-scheme: dark; }
                body {
                    --bg-color: #1c1917;
                    --text-color: #faf5f0;
                    --secondary-color: #a8a29e;
                    --link-color: #f97316;
                    --code-bg: rgba(249, 115, 22, 0.1);
                    --border-color: rgba(168, 162, 158, 0.2);
                    --blockquote-border: #78716c;
                    --blockquote-color: #d6d3d1;
                }
            """

        case .forest:
            // Calming green tones - natural and restful
            return """
                :root { color-scheme: light; }
                body {
                    --bg-color: #f0f4f1;
                    --text-color: #1a2e1a;
                    --secondary-color: #4a5f4a;
                    --link-color: #2d6a4f;
                    --code-bg: rgba(45, 106, 79, 0.08);
                    --border-color: rgba(45, 106, 79, 0.15);
                    --blockquote-border: #74a892;
                    --blockquote-color: #3d5a4c;
                }
            """

        case .ocean:
            // Cool blue-gray tones - clean and focused
            return """
                :root { color-scheme: light; }
                body {
                    --bg-color: #f4f7fa;
                    --text-color: #0f172a;
                    --secondary-color: #475569;
                    --link-color: #0891b2;
                    --code-bg: rgba(8, 145, 178, 0.06);
                    --border-color: rgba(71, 85, 105, 0.15);
                    --blockquote-border: #7dd3fc;
                    --blockquote-color: #334155;
                }
            """

        case .midnight:
            // Deep blue with gold accents - elegant night reading
            return """
                :root { color-scheme: dark; }
                body {
                    --bg-color: #0c1222;
                    --text-color: #e2e8f0;
                    --secondary-color: #94a3b8;
                    --link-color: #fbbf24;
                    --code-bg: rgba(251, 191, 36, 0.08);
                    --border-color: rgba(148, 163, 184, 0.15);
                    --blockquote-border: #475569;
                    --blockquote-color: #cbd5e1;
                }
            """
        }
    }

    /// Adds system accessibility adjustments without replacing the selected
    /// reading palette. The base colors remain stable for normal reading.
    func cssStyles(accessibilityContrast: Bool, reduceTransparency: Bool) -> String {
        var styles = cssStyles
        if accessibilityContrast {
            styles += """
                body {
                    --secondary-color: var(--text-color);
                    --link-color: var(--text-color);
                    --border-color: var(--text-color);
                    --blockquote-border: var(--text-color);
                    --blockquote-color: var(--text-color);
                }
                a { text-decoration-thickness: 2px; }
            """
        }
        if reduceTransparency {
            styles += """
                body {
                    --code-bg: var(--bg-color);
                    --border-color: var(--text-color);
                }
            """
        }
        return styles
    }

    /// SwiftUI colors for the theme, from the shared palette. The CSS above
    /// carries the same values for the web view.
    var backgroundColor: Color { palette.backgroundColor }
    var textColor: Color { palette.textColor }
    var secondaryTextColor: Color { palette.secondaryTextColor }
    var accentColor: Color { palette.accentColor }
    /// Subtly distinct from `backgroundColor`, for bars around the reading
    /// surface (the section picker, the status bar) so they read as chrome.
    var chromeBackground: Color { palette.chromeBackground }
}
