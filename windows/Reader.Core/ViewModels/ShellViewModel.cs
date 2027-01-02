using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using Reader.Core.Api;
using Reader.Core.Models;

namespace Reader.Core.ViewModels;

/// <summary>
/// The main window's state: the sidebar, the article list for the chosen
/// sidebar entry, and the open article.
/// </summary>
public sealed partial class ShellViewModel(ApiClient api, Func<DateTimeOffset>? clock = null) : ObservableObject
{
    public const int PageSize = 100;

    private readonly Func<DateTimeOffset> _now = clock ?? (() => DateTimeOffset.Now);
    private Dictionary<int, Feed> _feedsById = [];
    private int _listRequest;
    private int _articleRequest;

    /// <summary>All Articles, Unread, Saved, Featured.</summary>
    public ObservableCollection<SidebarItem> Lists { get; } =
    [
        new(new ArticleFilter.All(), "All Articles"),
        new(new ArticleFilter.Unread(), "Unread"),
        new(new ArticleFilter.Saved(), "Saved"),
        new(new ArticleFilter.Featured(), "Featured"),
    ];

    public ObservableCollection<SidebarItem> Feeds { get; } = [];
    public ObservableCollection<ArticleRow> Articles { get; } = [];

    [ObservableProperty]
    private SidebarItem? _selected;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(ShowEmptyList))]
    private bool _isLoadingList;

    [ObservableProperty]
    private bool _canLoadMore;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasArticle))]
    private ArticleDetail? _openArticle;

    [ObservableProperty]
    private bool _isLoadingArticle;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasError))]
    private string _errorMessage = "";

    public bool HasError => ErrorMessage.Length > 0;
    public bool HasArticle => OpenArticle is not null;
    public bool ShowEmptyList => !IsLoadingList && Articles.Count == 0 && !HasError;

    /// <summary>The feed's name for an article, or the name it kept when its feed was removed.</summary>
    public string SourceName(int feedId, string? fallback) =>
        _feedsById.TryGetValue(feedId, out var feed) ? feed.Name : fallback ?? "";

    /// <summary>Loads the sidebar, then the list for Unread (or whatever was chosen before).</summary>
    public async Task StartAsync()
    {
        await LoadFeedsAsync();
        await SelectAsync(Selected ?? Lists[1]);
    }

    public async Task LoadFeedsAsync()
    {
        try
        {
            var feeds = await api.GetFeedsAsync();
            _feedsById = feeds.ToDictionary(feed => feed.Id);
            Feeds.Clear();
            foreach (var feed in feeds.OrderBy(feed => feed.Name, StringComparer.CurrentCultureIgnoreCase))
            {
                Feeds.Add(new SidebarItem(new ArticleFilter.OneFeed(feed.Id), feed.Name, feed.UnreadCount));
            }
            Lists[1].Count = feeds.Sum(feed => feed.UnreadCount);
        }
        catch (Exception error)
        {
            ErrorMessage = ErrorText.For(error);
        }
    }

    /// <summary>Shows the list for a sidebar entry.</summary>
    public async Task SelectAsync(SidebarItem item)
    {
        Selected = item;
        var request = ++_listRequest;
        IsLoadingList = true;
        ErrorMessage = "";
        Articles.Clear();
        CanLoadMore = false;
        OnPropertyChanged(nameof(ShowEmptyList));
        try
        {
            var page = await api.GetArticlesAsync(item.Filter, PageSize);
            if (request != _listRequest)
            {
                return;
            }
            Append(page);
        }
        catch (Exception error) when (request == _listRequest)
        {
            ErrorMessage = ErrorText.For(error);
        }
        catch (Exception)
        {
            // An older request failed after a newer one started; the newer one reports.
        }
        finally
        {
            if (request == _listRequest)
            {
                IsLoadingList = false;
                OnPropertyChanged(nameof(ShowEmptyList));
            }
        }
    }

    /// <summary>Loads the list and the sidebar counts again.</summary>
    public async Task ReloadAsync()
    {
        await LoadFeedsAsync();
        if (Selected is { } item)
        {
            // Feeds were rebuilt, so a chosen feed is a new object with the same filter.
            var current = Feeds.Concat(Lists).FirstOrDefault(entry => entry.Filter == item.Filter) ?? Lists[1];
            await SelectAsync(current);
        }
    }

    /// <summary>Adds the next page to the end of the list.</summary>
    public async Task LoadMoreAsync()
    {
        if (!CanLoadMore || IsLoadingList || Selected is not { } item)
        {
            return;
        }
        var request = _listRequest;
        IsLoadingList = true;
        try
        {
            var page = await api.GetArticlesAsync(item.Filter, PageSize, Articles.Count);
            if (request == _listRequest)
            {
                Append(page);
            }
        }
        catch (Exception error) when (request == _listRequest)
        {
            ErrorMessage = ErrorText.For(error);
        }
        catch (Exception)
        {
        }
        finally
        {
            if (request == _listRequest)
            {
                IsLoadingList = false;
            }
        }
    }

    private void Append(IReadOnlyList<Article> page)
    {
        var now = _now();
        var seen = Articles.Select(row => row.Id).ToHashSet();
        foreach (var article in page)
        {
            if (seen.Add(article.Id))
            {
                Articles.Add(new ArticleRow(article, SourceName(article.FeedId, article.FeedName), now));
            }
        }
        CanLoadMore = page.Count >= PageSize;
    }

    /// <summary>Opens an article in the reader and marks it read.</summary>
    public async Task OpenAsync(ArticleRow row)
    {
        var request = ++_articleRequest;
        IsLoadingArticle = true;
        ErrorMessage = "";
        try
        {
            var detail = await api.GetArticleAsync(row.Id);
            if (request != _articleRequest)
            {
                return;
            }
            OpenArticle = detail;
        }
        catch (Exception error) when (request == _articleRequest)
        {
            ErrorMessage = ErrorText.For(error);
            return;
        }
        catch (Exception)
        {
            return;
        }
        finally
        {
            if (request == _articleRequest)
            {
                IsLoadingArticle = false;
            }
        }

        if (row.IsRead)
        {
            return;
        }
        try
        {
            await api.MarkReadAsync(row.Id);
            row.IsRead = true;
            AdjustUnread(row.Article.FeedId, -1);
        }
        catch (Exception)
        {
            // Reading goes on; the row stays unread and opening it again retries.
        }
    }

    private void AdjustUnread(int feedId, int change)
    {
        Lists[1].Count = Math.Max(0, Lists[1].Count + change);
        var feed = Feeds.FirstOrDefault(item => item.Filter is ArticleFilter.OneFeed one && one.FeedId == feedId);
        if (feed is not null)
        {
            feed.Count = Math.Max(0, feed.Count + change);
        }
    }

    /// <summary>The name shown over the open article.</summary>
    public string OpenArticleSource =>
        OpenArticle is { } article ? SourceName(article.FeedId, article.SiteName ?? article.FeedName) : "";
}
