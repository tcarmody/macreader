using System.Globalization;
using System.Text.Json;
using Reader.Core.Html;
using Reader.Core.Models;

namespace Reader.Core.Tests;

public class ReaderHtmlTests
{
    private static ArticleDetail Detail() => JsonSerializer.Deserialize<ArticleDetail>(
        FakeServer.Detail, new JsonSerializerOptions { PropertyNamingPolicy = JsonNamingPolicy.SnakeCaseLower })!;

    [Fact]
    public void The_page_shows_the_headline_once_decoded_and_escaped()
    {
        var page = ReaderHtml.Page(Detail(), "Alpha & Co");

        Assert.Contains("<h1 class=\"headline\">Tom &amp; Jerry’s day</h1>", page);
        Assert.DoesNotContain("<h1>Tom", page);
        Assert.Contains("Alpha &amp; Co", page);
        Assert.Contains("<p>Body <a href=\"https://x.example\">link</a>.</p>", page);
    }

    [Fact]
    public void The_summary_and_key_points_are_escaped_text()
    {
        var page = ReaderHtml.Page(Detail(), null);

        Assert.Contains("<p>Full summary.</p><p>Second paragraph.</p>", page);
        Assert.Contains("<li>First &lt;point&gt;</li>", page);
        Assert.DoesNotContain("class=\"kicker\"", page);
    }

    [Fact]
    public void The_page_forbids_scripts()
    {
        var page = ReaderHtml.Page(Detail(), null);

        Assert.Contains("Content-Security-Policy", page);
        Assert.Contains("default-src 'none'", page);
        Assert.DoesNotContain("script-src", page);
    }

    [Fact]
    public void An_article_without_text_says_so_and_has_no_summary_box()
    {
        var bare = new ArticleDetail(1, 1, "https://a.example/1", "Title only");

        var page = ReaderHtml.Page(bare, "Alpha");

        Assert.Contains("This article has no text yet.", page);
        Assert.DoesNotContain("<section class=\"summary\"", page);
    }

    [Theory]
    [InlineData("<h2>The Long Headline Of The Story | Site</h2><p>x</p>", "The Long Headline of the Story", "<p>x</p>")]
    [InlineData("<h1 class=\"t\">“Quoted” title</h1><p>x</p>", "\"Quoted\" title", "<p>x</p>")]
    [InlineData("<h2>Another heading</h2><p>x</p>", "The title", "<h2>Another heading</h2><p>x</p>")]
    [InlineData("<h3>The title</h3>", "The title", "<h3>The title</h3>")]
    public void A_repeated_headline_is_dropped_from_the_text(string html, string title, string expected)
    {
        Assert.Equal(expected, ReaderHtml.RemovingRepeatedTitle(html, title));
    }

    [Fact]
    public void Plain_text_drops_tags_and_decodes_entities()
    {
        Assert.Equal("Tom & Jerry’s day", ReaderHtml.PlainText(" Tom &amp; <em>Jerry</em>&#8217;s day "));
    }

    [Fact]
    public void Dates_read_as_utc_and_show_relative_to_now()
    {
        var now = new DateTimeOffset(2027, 1, 2, 12, 0, 0, TimeSpan.Zero);
        var en = CultureInfo.GetCultureInfo("en-US");

        Assert.Equal(new DateTimeOffset(2027, 1, 2, 9, 0, 0, TimeSpan.Zero), DateText.Parse("2027-01-02T09:00:00"));
        Assert.Equal("3 hr ago", DateText.Relative(DateText.Parse("2027-01-02T09:00:00"), now, en));
        Assert.Equal("5 min ago", DateText.Relative(DateText.Parse("2027-01-02T11:55:00+00:00"), now, en));
        Assert.Equal("Just now", DateText.Relative(now.AddMinutes(3), now, en));
        Assert.Equal("Yesterday", DateText.Relative(now.AddHours(-30), now, en));
        Assert.Equal("", DateText.Relative(DateText.Parse("not a date"), now, en));
        Assert.Equal("", DateText.Relative(DateText.Parse(null), now, en));
    }
}
