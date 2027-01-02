using System.Net;
using Reader.Core.Models;
using Reader.Core.ViewModels;

namespace Reader.Core.Tests;

public class ViewModelTests
{
    private static readonly DateTimeOffset Now = new(2027, 1, 2, 12, 0, 0, TimeSpan.Zero);

    private static (FakeServer Server, ShellViewModel Shell) Shell()
    {
        var server = new FakeServer();
        server.Json("/feeds", FakeServer.Feeds);
        server.Json("/articles", FakeServer.Articles);
        server.Json("/articles/10", FakeServer.Detail);
        server.Json("/articles/10/read", "{}");
        return (server, new ShellViewModel(server.Client(), () => Now));
    }

    [Fact]
    public async Task Starting_loads_feeds_by_name_and_opens_unread()
    {
        var (server, shell) = Shell();

        await shell.StartAsync();

        Assert.Equal(["alpha", "Beta"], shell.Feeds.Select(feed => feed.Title));
        Assert.Equal(7, shell.Lists[1].Count);
        Assert.Same(shell.Lists[1], shell.Selected);
        Assert.Contains("unread_only=true", server.Requests[1].RequestUri!.Query);
        Assert.Equal(2, shell.Articles.Count);
        Assert.False(shell.IsLoadingList);
        Assert.False(shell.CanLoadMore);
    }

    [Fact]
    public async Task Rows_show_decoded_titles_feed_names_and_previews()
    {
        var (_, shell) = Shell();
        await shell.StartAsync();

        var first = shell.Articles[0];
        var second = shell.Articles[1];

        Assert.Equal("Tom & Jerry’s day", first.Title);
        Assert.Equal("alpha", first.Source);
        Assert.Equal("A brief.", first.Preview);
        Assert.Equal("3 hr ago", first.Date);
        Assert.Equal("Unread, Featured, Tom & Jerry’s day, alpha, 3 hr ago", first.AccessibleName);
        Assert.Equal("Gone Feed", second.Source);
        Assert.False(second.HasPreview);
    }

    [Fact]
    public async Task Opening_an_article_marks_it_read_and_lowers_the_counts()
    {
        var (server, shell) = Shell();
        await shell.StartAsync();

        await shell.OpenAsync(shell.Articles[0]);

        Assert.Equal(10, shell.OpenArticle!.Id);
        Assert.Equal("alpha", shell.OpenArticleSource);
        Assert.True(shell.Articles[0].IsRead);
        Assert.Equal(6, shell.Lists[1].Count);
        Assert.Equal(3, shell.Feeds[0].Count);
        Assert.Contains(server.Requests, request => request.RequestUri!.AbsolutePath == "/articles/10/read");
    }

    [Fact]
    public async Task An_article_already_read_is_not_marked_again()
    {
        var (server, shell) = Shell();
        server.Json("/articles/11", FakeServer.Detail);
        await shell.StartAsync();

        await shell.OpenAsync(shell.Articles[1]);

        Assert.DoesNotContain(server.Requests, request => request.Method == HttpMethod.Post);
        Assert.Equal(7, shell.Lists[1].Count);
    }

    [Fact]
    public async Task A_failed_mark_read_leaves_the_row_unread_and_the_article_open()
    {
        var (server, shell) = Shell();
        server.Json("/articles/10/read", "{}", HttpStatusCode.InternalServerError);
        await shell.StartAsync();

        await shell.OpenAsync(shell.Articles[0]);

        Assert.NotNull(shell.OpenArticle);
        Assert.False(shell.Articles[0].IsRead);
        Assert.Equal(7, shell.Lists[1].Count);
        Assert.False(shell.HasError);
    }

    [Fact]
    public async Task A_list_that_fails_to_load_says_why()
    {
        var (server, shell) = Shell();
        server.Json("/articles", "oops", HttpStatusCode.BadGateway);

        await shell.StartAsync();

        Assert.True(shell.HasError);
        Assert.Contains("502", shell.ErrorMessage);
        Assert.False(shell.ShowEmptyList);
    }

    [Fact]
    public async Task A_full_page_offers_more_and_the_next_page_is_appended_without_repeats()
    {
        var (server, shell) = Shell();
        var page = "[" + string.Join(",", Enumerable.Range(1, ShellViewModel.PageSize).Select(id =>
            $$"""{"id": {{id}}, "feed_id": 1, "url": "https://a.example/{{id}}", "title": "T{{id}}", "created_at": "2027-01-01T00:00:00"}""")) + "]";
        server.Json("/articles", page);
        await shell.StartAsync();
        Assert.True(shell.CanLoadMore);

        server.Json("/articles", """[{"id": 100, "feed_id": 1, "url": "u", "title": "again"}, {"id": 101, "feed_id": 1, "url": "u", "title": "new"}]""");
        await shell.LoadMoreAsync();

        Assert.Equal(101, shell.Articles.Count);
        Assert.Equal("?unread_only=true&limit=100&offset=100", server.Requests[^1].RequestUri!.Query);
        Assert.False(shell.CanLoadMore);
    }

    [Fact]
    public async Task Signing_in_checks_the_key_against_feeds_and_saves_it()
    {
        var server = new FakeServer();
        server.Json("/feeds", FakeServer.Feeds);
        var keys = new MemoryKeyStore();
        var signIn = new SignInViewModel(server.Client, keys) { Key = "  good-key  " };

        var client = await signIn.SignInAsync();

        Assert.NotNull(client);
        Assert.Equal("good-key", keys.Key);
        Assert.Equal("good-key", server.Requests[0].Headers.GetValues("X-API-Key").Single());
        Assert.Equal("", signIn.Key);
    }

    [Fact]
    public async Task A_wrong_key_is_not_saved_and_says_so()
    {
        var server = new FakeServer();
        server.Json("/feeds", "{}", HttpStatusCode.Unauthorized);
        var keys = new MemoryKeyStore();
        var signIn = new SignInViewModel(server.Client, keys) { Key = "bad" };

        var client = await signIn.SignInAsync();

        Assert.Null(client);
        Assert.Null(keys.Key);
        Assert.Equal("That key wasn't accepted. Check it and try again.", signIn.ErrorMessage);
        Assert.Equal("bad", signIn.Key);
    }

    [Fact]
    public async Task No_network_at_sign_in_is_not_blamed_on_the_key()
    {
        var server = new FakeServer { Failure = new HttpRequestException("no route") };
        var signIn = new SignInViewModel(server.Client, new MemoryKeyStore()) { Key = "k" };

        await signIn.SignInAsync();

        Assert.Contains("couldn't reach the server", signIn.ErrorMessage);
    }

    [Fact]
    public void An_empty_key_cannot_be_submitted()
    {
        var signIn = new SignInViewModel(new FakeServer().Client, new MemoryKeyStore()) { Key = "   " };
        Assert.False(signIn.CanSignIn);
    }
}
