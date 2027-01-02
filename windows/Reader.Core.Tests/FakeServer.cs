using System.Net;
using System.Text;
using Reader.Core.Api;

namespace Reader.Core.Tests;

/// <summary>Stands in for the backend: records requests and answers from a table of paths.</summary>
internal sealed class FakeServer : HttpMessageHandler
{
    public List<HttpRequestMessage> Requests { get; } = [];
    public Dictionary<string, (HttpStatusCode Status, string Body)> Routes { get; } = [];
    public Exception? Failure { get; set; }

    public void Json(string path, string body, HttpStatusCode status = HttpStatusCode.OK) =>
        Routes[path] = (status, body);

    public ApiClient Client(string key = "test-key") =>
        new(new HttpClient(this), key, new Uri("https://reader.test"));

    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancel)
    {
        Requests.Add(request);
        if (Failure is not null)
        {
            throw Failure;
        }
        var path = request.RequestUri!.AbsolutePath;
        var (status, body) = Routes.TryGetValue(path, out var route)
            ? route
            : (HttpStatusCode.NotFound, "{\"detail\":\"Not Found\"}");
        return Task.FromResult(new HttpResponseMessage(status)
        {
            Content = new StringContent(body, Encoding.UTF8, "application/json"),
        });
    }

    public const string Feeds = """
        [
          {"id": 2, "url": "https://b.example/feed", "name": "Beta", "category": null,
           "unread_count": 3, "last_fetched": "2027-01-02T10:00:00", "fetch_error": null, "is_public": false},
          {"id": 1, "url": "https://a.example/feed", "name": "alpha", "category": "News",
           "unread_count": 4, "last_fetched": null}
        ]
        """;

    public const string Articles = """
        [
          {"id": 10, "feed_id": 1, "url": "https://a.example/1", "source_url": null,
           "title": "Tom &amp; Jerry&#8217;s day", "summary_short": "Short.", "is_read": false,
           "is_bookmarked": false, "published_at": "2027-01-02T09:00:00", "created_at": "2027-01-02T09:05:00",
           "reading_time_minutes": 4, "author": "A. Writer", "feed_name": null, "brief": "A brief.",
           "key_points": ["First point"], "related_link_count": 0, "has_chat": false,
           "is_featured": true, "featured_at": "2027-01-02T09:30:00", "featured_note": null,
           "promoted_to_composer": null, "featured_image": null, "a_field_added_later": 1},
          {"id": 11, "feed_id": 99, "url": "https://gone.example/2", "title": "Old story",
           "summary_short": null, "is_read": true, "is_bookmarked": true,
           "published_at": null, "created_at": "2026-12-01T00:00:00", "feed_name": "Gone Feed"}
        ]
        """;

    public const string Detail = """
        {"id": 10, "feed_id": 1, "url": "https://a.example/1", "title": "Tom &amp; Jerry&#8217;s day",
         "content": "<h1>Tom &amp; Jerry’s day</h1><p>Body <a href=\"https://x.example\">link</a>.</p>",
         "summary_short": "Short.", "summary_full": "Full summary.\nSecond paragraph.",
         "key_points": ["First <point>", "Second point"], "is_read": false, "is_bookmarked": false,
         "published_at": "2027-01-02T09:00:00", "created_at": "2027-01-02T09:05:00",
         "author": "A. Writer", "reading_time_minutes": 4, "word_count": 800, "site_name": "Alpha Site",
         "related_links": null, "is_featured": true}
        """;
}

internal sealed class MemoryKeyStore : IKeyStore
{
    public string? Key { get; private set; }
    public string? Load() => Key;
    public void Save(string key) => Key = key;
    public void Delete() => Key = null;
}
