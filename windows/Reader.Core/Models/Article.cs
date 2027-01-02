namespace Reader.Core.Models;

/// <summary>An article in a list, as <c>GET /articles</c> returns it.</summary>
public sealed record Article(
    int Id,
    int FeedId,
    string Url,
    string Title,
    string? SourceUrl = null,
    string? SummaryShort = null,
    bool IsRead = false,
    bool IsBookmarked = false,
    string? PublishedAt = null,
    string? CreatedAt = null,
    int? ReadingTimeMinutes = null,
    string? Author = null,
    string? FeedName = null,
    string? Brief = null,
    IReadOnlyList<string>? KeyPoints = null,
    bool IsFeatured = false,
    string? FeaturedNote = null,
    string? FeaturedImage = null);

/// <summary>An article with its text and summary, as <c>GET /articles/{id}</c> returns it.</summary>
public sealed record ArticleDetail(
    int Id,
    int FeedId,
    string Url,
    string Title,
    string? SourceUrl = null,
    string? Content = null,
    string? SummaryShort = null,
    string? SummaryFull = null,
    IReadOnlyList<string>? KeyPoints = null,
    bool IsRead = false,
    bool IsBookmarked = false,
    string? PublishedAt = null,
    string? CreatedAt = null,
    string? Author = null,
    int? ReadingTimeMinutes = null,
    int? WordCount = null,
    string? FeaturedImage = null,
    string? SiteName = null,
    string? FeedName = null,
    bool IsFeatured = false,
    string? FeaturedNote = null);
