namespace Reader.Core.Models;

/// <summary>A feed subscription, as <c>GET /feeds</c> returns it.</summary>
public sealed record Feed(
    int Id,
    string Url,
    string Name,
    string? Category = null,
    int UnreadCount = 0,
    string? LastFetched = null,
    string? FetchError = null,
    bool IsPublic = false);
