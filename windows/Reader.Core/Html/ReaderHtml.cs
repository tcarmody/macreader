using System.Net;
using System.Text;
using System.Text.RegularExpressions;
using Reader.Core.Models;

namespace Reader.Core.Html;

/// <summary>
/// Builds the page the reader's web view shows. The stylesheet is the Mac and
/// iPhone apps' (<c>ReaderHTML.swift</c>), so an article reads the same here.
/// </summary>
public static partial class ReaderHtml
{
    /// <summary>
    /// The page for one article: headline, byline, the summary and key points
    /// when there are any, then the article text. Scripts and everything but
    /// images and inline styles are turned off by the page's own policy, since
    /// the text comes from the open web.
    /// </summary>
    public static string Page(ArticleDetail article, string? sourceName, string fontFamily = DefaultFontFamily)
    {
        var title = PlainText(article.Title);
        var html = new StringBuilder();
        html.Append("<!DOCTYPE html><html><head><meta charset=\"utf-8\">");
        html.Append("<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; ");
        html.Append("img-src https: http: data:; media-src https:; style-src 'unsafe-inline'\">");
        html.Append("<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">");
        html.Append("<style>").Append(Styles(fontFamily)).Append("</style></head><body><main>");

        html.Append("<header class=\"reader-header\">");
        if (!string.IsNullOrWhiteSpace(sourceName))
        {
            html.Append("<p class=\"kicker\">").Append(Escape(PlainText(sourceName))).Append("</p>");
        }
        html.Append("<h1 class=\"headline\">").Append(Escape(title)).Append("</h1>");
        var byline = Byline(article);
        if (byline.Length > 0)
        {
            html.Append("<p class=\"byline\">").Append(Escape(byline)).Append("</p>");
        }
        html.Append("</header>");

        var summary = article.SummaryFull ?? article.SummaryShort;
        var points = article.KeyPoints ?? [];
        if (!string.IsNullOrWhiteSpace(summary) || points.Count > 0)
        {
            html.Append("<section class=\"summary\" aria-label=\"Summary\"><h2>Summary</h2>");
            if (!string.IsNullOrWhiteSpace(summary))
            {
                foreach (var paragraph in summary.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
                {
                    html.Append("<p>").Append(Escape(paragraph)).Append("</p>");
                }
            }
            if (points.Count > 0)
            {
                html.Append("<ul>");
                foreach (var point in points)
                {
                    html.Append("<li>").Append(Escape(point)).Append("</li>");
                }
                html.Append("</ul>");
            }
            html.Append("</section>");
        }

        html.Append("<article>");
        if (string.IsNullOrWhiteSpace(article.Content))
        {
            html.Append("<p class=\"empty\">This article has no text yet. Open it in the browser to read it.</p>");
        }
        else
        {
            html.Append(RemovingRepeatedTitle(article.Content, article.Title));
        }
        html.Append("</article></main></body></html>");
        return html.ToString();
    }

    /// <summary>A page that only carries the reader's background, for when nothing is open.</summary>
    public static string EmptyPage() =>
        $"<!DOCTYPE html><html><head><meta charset=\"utf-8\"><style>{Styles(DefaultFontFamily)}</style></head><body></body></html>";

    /// <summary>
    /// Serif text faces Windows ships. The bundled reading faces (Newsreader
    /// and the rest) arrive with the type themes.
    /// </summary>
    public const string DefaultFontFamily = "Georgia, Cambria, \"Times New Roman\", serif";

    private const string HeadlineFontFamily = "\"Segoe UI Variable Display\", \"Segoe UI\", sans-serif";

    private static string Byline(ArticleDetail article)
    {
        var parts = new List<string>();
        if (!string.IsNullOrWhiteSpace(article.Author))
        {
            parts.Add(PlainText(article.Author));
        }
        var date = DateText.Long(DateText.Parse(article.PublishedAt ?? article.CreatedAt));
        if (date.Length > 0)
        {
            parts.Add(date);
        }
        if (article.ReadingTimeMinutes is > 0)
        {
            parts.Add($"{article.ReadingTimeMinutes} min read");
        }
        return string.Join(" · ", parts);
    }

    /// <summary>Text with entities decoded and tags removed, as titles from feeds need.</summary>
    public static string PlainText(string text) =>
        WebUtility.HtmlDecode(TagPattern().Replace(text, "")).Trim();

    private static string Escape(string text) => WebUtility.HtmlEncode(text);

    /// <summary>
    /// Article HTML without its own copy of the headline. Publishers often
    /// open the body with the title as an h1 or h2; the reader already shows
    /// the title above the text, so the first such heading near the top that
    /// says the same thing is dropped.
    /// </summary>
    public static string RemovingRepeatedTitle(string html, string title)
    {
        var wanted = Comparable(title);
        if (wanted.Length < 4)
        {
            return html;
        }
        var top = html.Length > 6000 ? html[..6000] : html;
        foreach (Match match in HeadingPattern().Matches(top))
        {
            if (SameHeadline(Comparable(match.Groups[2].Value), wanted))
            {
                return html.Remove(match.Index, match.Length);
            }
        }
        return html;
    }

    private static bool SameHeadline(string a, string b)
    {
        if (a == b)
        {
            return true;
        }
        var (shorter, longer) = a.Length < b.Length ? (a, b) : (b, a);
        return shorter.Length >= 20 && longer.StartsWith(shorter, StringComparison.Ordinal);
    }

    /// <summary>Letters and digits only, lowercased, with tags and entities removed.</summary>
    private static string Comparable(string text)
    {
        var plain = EntityPattern().Replace(TagPattern().Replace(text, " "), " ");
        return new string(plain.ToLowerInvariant().Where(char.IsLetterOrDigit).ToArray());
    }

    [GeneratedRegex(@"<h([12])\b[^>]*>(.*?)</h\1\s*>", RegexOptions.IgnoreCase | RegexOptions.Singleline)]
    private static partial Regex HeadingPattern();

    [GeneratedRegex("<[^>]+>")]
    private static partial Regex TagPattern();

    [GeneratedRegex("&[#a-zA-Z0-9]+;")]
    private static partial Regex EntityPattern();

    private static string Styles(string fontFamily) => $$"""
        :root { color-scheme: light dark; }
        @media (prefers-color-scheme: dark) {
            body {
                --bg-color: #1a1a1a;
                --text-color: #e8e8e8;
                --secondary-color: #999999;
                --link-color: #6cb6ff;
                --code-bg: rgba(255, 255, 255, 0.08);
                --border-color: rgba(255, 255, 255, 0.12);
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
                --blockquote-color: #666666;
            }
        }
        @media (forced-colors: active) {
            body {
                --bg-color: Canvas;
                --text-color: CanvasText;
                --secondary-color: CanvasText;
                --link-color: LinkText;
                --border-color: CanvasText;
                --blockquote-color: CanvasText;
            }
        }
        body {
            font-family: {{fontFamily}};
            font-size: 18px;
            line-height: 1.6;
            color: var(--text-color);
            background: var(--bg-color);
            margin: 0;
            padding: 24px 32px 48px;
            overflow-wrap: break-word;
        }
        main { max-width: 680px; margin: 0 auto; }
        .kicker {
            font-family: {{HeadlineFontFamily}};
            font-size: 13px;
            font-weight: 600;
            letter-spacing: 0.04em;
            text-transform: uppercase;
            color: var(--secondary-color);
            margin: 0 0 8px;
        }
        .headline {
            font-family: {{HeadlineFontFamily}};
            font-size: 2em;
            font-weight: 700;
            line-height: 1.15;
            margin: 0 0 12px;
        }
        .byline {
            font-family: {{HeadlineFontFamily}};
            font-size: 14px;
            color: var(--secondary-color);
            margin: 0 0 24px;
        }
        .summary {
            border: 1px solid var(--border-color);
            border-radius: 8px;
            padding: 4px 20px 8px;
            margin: 0 0 28px;
            background: var(--code-bg);
        }
        .summary h2 {
            font-family: {{HeadlineFontFamily}};
            font-size: 13px;
            font-weight: 600;
            letter-spacing: 0.04em;
            text-transform: uppercase;
            color: var(--secondary-color);
            margin: 16px 0 8px;
        }
        .empty { color: var(--secondary-color); }
        a { color: var(--link-color); }
        img, video { max-width: 100%; height: auto; border-radius: 4px; }
        pre, code {
            background: var(--code-bg);
            border-radius: 4px;
            padding: 2px 6px;
            font-family: "Cascadia Mono", Consolas, monospace;
            font-size: 14px;
        }
        pre { padding: 12px; overflow-x: auto; }
        pre code { padding: 0; background: none; }
        blockquote {
            border-left: 3px solid var(--border-color);
            margin: 16px 0;
            padding-left: 16px;
            color: var(--blockquote-color);
        }
        article h1, article h2, article h3, article h4, article h5, article h6 {
            font-family: {{HeadlineFontFamily}};
            margin-top: 24px;
            margin-bottom: 12px;
            font-weight: 600;
        }
        article h1 { font-size: 1.5em; }
        article h2 { font-size: 1.3em; }
        article h3 { font-size: 1.1em; }
        p { margin: 12px 0; }
        ul, ol { padding-left: 24px; }
        li { margin: 4px 0; }
        table { border-collapse: collapse; width: 100%; margin: 16px 0; }
        th, td { border: 1px solid var(--border-color); padding: 8px; text-align: left; }
        th { background: var(--code-bg); }
        hr { border: none; border-top: 1px solid var(--border-color); margin: 24px 0; }
        """;
}
