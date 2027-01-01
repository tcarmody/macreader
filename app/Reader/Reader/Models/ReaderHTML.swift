import Foundation
import DPUI

/// The reader's stylesheet, shared by the Mac and iOS article web views so
/// an article reads the same on both.
enum ReaderHTML {
    /// The contents of the page's `<style>` element: the bundled reading
    /// faces the font list names, the theme's colors, and the article
    /// typography.
    static func styles(
        fontFamily: String,
        headlineTheme: TypeTheme? = nil,
        fontSize: CGFloat,
        lineHeight: CGFloat,
        theme: ArticleTheme,
        accessibilityContrast: Bool,
        reduceTransparency: Bool
    ) -> String {
        """
        \(BundledFont.fontFaceCSS(for: fontFamily))
        \(headlineTheme.map { BundledFont.fontFaceCSS(for: $0.headlineCSSFontFamily) } ?? "")
        \(theme.cssStyles(accessibilityContrast: accessibilityContrast, reduceTransparency: reduceTransparency))
        body {
            font-family: \(fontFamily);
            font-size: \(Int(fontSize))px;
            line-height: \(lineHeight);
            color: var(--text-color);
            background: var(--bg-color);
            margin: 0;
            padding: 12px;
            word-wrap: break-word;
            overflow-wrap: break-word;
            overflow: hidden;
            border-radius: 8px;
        }
        a {
            color: var(--link-color);
        }
        img {
            max-width: 100%;
            height: auto;
            border-radius: 4px;
        }
        pre, code {
            background: var(--code-bg);
            border-radius: 4px;
            padding: 2px 6px;
            font-family: "SF Mono", Monaco, Menlo, monospace;
            font-size: 13px;
        }
        pre {
            padding: 12px;
            overflow-x: auto;
        }
        pre code {
            padding: 0;
            background: none;
        }
        blockquote {
            border-left: 3px solid var(--border-color);
            margin: 16px 0;
            padding-left: 16px;
            color: var(--blockquote-color);
        }
        h1, h2, h3, h4, h5, h6 {
            margin-top: 24px;
            margin-bottom: 12px;
            font-weight: \(headlineTheme?.headlineCSSWeight ?? 600);
            \(headlineTheme.map { "font-family: \($0.headlineCSSFontFamily);" } ?? "")
        }
        h1 { font-size: 1.5em; }
        h2 { font-size: 1.3em; }
        h3 { font-size: 1.1em; }
        p {
            margin: 12px 0;
        }
        ul, ol {
            padding-left: 24px;
        }
        li {
            margin: 4px 0;
        }
        table {
            border-collapse: collapse;
            width: 100%;
            margin: 16px 0;
        }
        th, td {
            border: 1px solid var(--border-color);
            padding: 8px;
            text-align: left;
        }
        th {
            background: var(--code-bg);
        }
        hr {
            border: none;
            border-top: 1px solid var(--border-color);
            margin: 24px 0;
        }
        """
    }
}
