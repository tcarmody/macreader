namespace Reader.Core.Models;

/// <summary>
/// What the article list shows. The names follow the Mac app's sidebar:
/// All Articles, Unread, Saved, Featured, or one feed.
/// </summary>
public abstract record ArticleFilter
{
    private ArticleFilter() { }

    public sealed record All : ArticleFilter;
    public sealed record Unread : ArticleFilter;
    public sealed record Saved : ArticleFilter;
    public sealed record Featured : ArticleFilter;
    public sealed record OneFeed(int FeedId) : ArticleFilter;

    /// <summary>The query string <c>GET /articles</c> takes for this filter.</summary>
    public IEnumerable<KeyValuePair<string, string>> QueryItems() => this switch
    {
        Unread => [new("unread_only", "true")],
        Saved => [new("bookmarked_only", "true")],
        Featured => [new("featured_only", "true")],
        OneFeed feed => [new("feed_id", feed.FeedId.ToString(System.Globalization.CultureInfo.InvariantCulture))],
        _ => [],
    };
}
