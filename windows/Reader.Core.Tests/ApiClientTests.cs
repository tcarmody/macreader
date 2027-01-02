using System.Net;
using Reader.Core.Api;
using Reader.Core.Models;

namespace Reader.Core.Tests;

public class ApiClientTests
{
    [Fact]
    public async Task Feeds_are_decoded_from_snake_case_and_carry_the_key()
    {
        var server = new FakeServer();
        server.Json("/feeds", FakeServer.Feeds);

        var feeds = await server.Client("secret").GetFeedsAsync();

        Assert.Equal(2, feeds.Count);
        Assert.Equal("Beta", feeds[0].Name);
        Assert.Equal(3, feeds[0].UnreadCount);
        Assert.Equal("News", feeds[1].Category);
        Assert.False(feeds[1].IsPublic);
        Assert.Equal("secret", server.Requests[0].Headers.GetValues("X-API-Key").Single());
    }

    [Fact]
    public async Task Articles_tolerate_missing_and_unknown_fields()
    {
        var server = new FakeServer();
        server.Json("/articles", FakeServer.Articles);

        var articles = await server.Client().GetArticlesAsync(new ArticleFilter.All());

        Assert.Equal(10, articles[0].Id);
        Assert.True(articles[0].IsFeatured);
        Assert.Equal(["First point"], articles[0].KeyPoints);
        Assert.Equal("Gone Feed", articles[1].FeedName);
        Assert.Null(articles[1].PublishedAt);
        Assert.True(articles[1].IsBookmarked);
    }

    [Theory]
    [InlineData("all", "?limit=100")]
    [InlineData("unread", "?unread_only=true&limit=100")]
    [InlineData("saved", "?bookmarked_only=true&limit=100")]
    [InlineData("featured", "?featured_only=true&limit=100")]
    [InlineData("feed", "?feed_id=7&limit=100")]
    public async Task Each_filter_sends_the_query_the_backend_expects(string name, string query)
    {
        ArticleFilter filter = name switch
        {
            "unread" => new ArticleFilter.Unread(),
            "saved" => new ArticleFilter.Saved(),
            "featured" => new ArticleFilter.Featured(),
            "feed" => new ArticleFilter.OneFeed(7),
            _ => new ArticleFilter.All(),
        };
        var server = new FakeServer();
        server.Json("/articles", "[]");

        await server.Client().GetArticlesAsync(filter);

        Assert.Equal(query, server.Requests[0].RequestUri!.Query);
    }

    [Fact]
    public async Task A_later_page_sends_its_offset()
    {
        var server = new FakeServer();
        server.Json("/articles", "[]");

        await server.Client().GetArticlesAsync(new ArticleFilter.All(), limit: 50, offset: 100);

        Assert.Equal("?limit=50&offset=100", server.Requests[0].RequestUri!.Query);
    }

    [Fact]
    public async Task Mark_read_posts_the_state_as_a_query()
    {
        var server = new FakeServer();
        server.Json("/articles/10/read", "{}");

        await server.Client().MarkReadAsync(10, isRead: false);

        var request = server.Requests.Single();
        Assert.Equal(HttpMethod.Post, request.Method);
        Assert.Equal("https://reader.test/articles/10/read?is_read=false", request.RequestUri!.ToString());
    }

    [Fact]
    public async Task A_rejected_key_is_reported_as_unauthorized()
    {
        var server = new FakeServer();
        server.Json("/feeds", "{\"detail\":\"Invalid API key\"}", HttpStatusCode.Unauthorized);

        var error = await Assert.ThrowsAsync<ApiException>(() => server.Client().GetFeedsAsync());

        Assert.True(error.IsUnauthorized);
        Assert.Contains("Invalid API key", error.Body);
    }
}
