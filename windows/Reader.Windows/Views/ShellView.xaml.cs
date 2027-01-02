using System.Collections.Specialized;
using System.ComponentModel;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.Web.WebView2.Core;
using Reader.Core.Html;
using Reader.Core.Models;
using Reader.Core.ViewModels;

namespace Reader.WinApp.Views;

/// <summary>The reader: sidebar, article list and article, side by side.</summary>
public sealed partial class ShellView : UserControl
{
    private readonly Dictionary<SidebarItem, NavigationViewItem> _entries = [];
    private bool _buildingSidebar;
    private bool _sidebarRebuildQueued;
    private bool _webViewReady;
    private bool _webViewFailed;

    public ShellView(ShellViewModel viewModel)
    {
        ViewModel = viewModel;
        InitializeComponent();

        ViewModel.Feeds.CollectionChanged += Feeds_CollectionChanged;
        ViewModel.PropertyChanged += ViewModel_PropertyChanged;
        Loaded += ShellView_Loaded;
    }

    public ShellViewModel ViewModel { get; }

    /// <summary>Raised once the person confirms signing out.</summary>
    public event EventHandler? SignedOut;

    private async void ShellView_Loaded(object sender, RoutedEventArgs e)
    {
        Loaded -= ShellView_Loaded;
        BuildSidebar();
        await ViewModel.StartAsync();
        BuildSidebar();
    }

    // MARK: Sidebar

    private void Feeds_CollectionChanged(object? sender, NotifyCollectionChangedEventArgs e)
    {
        // A reload clears the feeds and adds them one by one; rebuild once it settles.
        if (_sidebarRebuildQueued)
        {
            return;
        }
        _sidebarRebuildQueued = true;
        DispatcherQueue.TryEnqueue(BuildSidebar);
    }

    private void BuildSidebar()
    {
        _sidebarRebuildQueued = false;
        _buildingSidebar = true;
        try
        {
            Sidebar.MenuItems.Clear();
            var current = ViewModel.Lists.Concat(ViewModel.Feeds).ToHashSet();
            foreach (var gone in _entries.Keys.Where(item => !current.Contains(item)).ToList())
            {
                _entries.Remove(gone);
            }
            NavigationViewItem? selected = null;
            foreach (var item in ViewModel.Lists)
            {
                var entry = MenuItem(item, ListIcon(item.Filter));
                Sidebar.MenuItems.Add(entry);
                if (Same(item, ViewModel.Selected))
                {
                    selected = entry;
                }
            }
            if (ViewModel.Feeds.Count > 0)
            {
                Sidebar.MenuItems.Add(new NavigationViewItemSeparator());
                Sidebar.MenuItems.Add(new NavigationViewItemHeader { Content = "Feeds" });
                foreach (var item in ViewModel.Feeds)
                {
                    var entry = MenuItem(item, Symbol.Page2);
                    Sidebar.MenuItems.Add(entry);
                    if (Same(item, ViewModel.Selected))
                    {
                        selected = entry;
                    }
                }
            }
            Sidebar.SelectedItem = selected;
        }
        finally
        {
            _buildingSidebar = false;
        }
    }

    private static bool Same(SidebarItem item, SidebarItem? other) =>
        other is not null && item.Filter == other.Filter;

    private static Symbol ListIcon(ArticleFilter filter) => filter switch
    {
        ArticleFilter.Unread => Symbol.Mail,
        ArticleFilter.Saved => Symbol.Bookmarks,
        ArticleFilter.Featured => Symbol.Favorite,
        _ => Symbol.Library,
    };

    private NavigationViewItem MenuItem(SidebarItem item, Symbol icon)
    {
        if (_entries.TryGetValue(item, out var existing))
        {
            return existing;
        }
        var badge = new InfoBadge();
        var entry = new NavigationViewItem
        {
            Content = item.Title,
            Icon = new SymbolIcon(icon),
            Tag = item,
            InfoBadge = badge,
        };
        ToolTipService.SetToolTip(entry, item.Title);

        void Update()
        {
            badge.Value = item.Count;
            badge.Visibility = item.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
            Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(
                entry, item.Count > 0 ? $"{item.Title}, {item.Count} unread" : item.Title);
        }

        Update();
        item.PropertyChanged += (_, _) => Update();
        _entries[item] = entry;
        return entry;
    }

    private async void Sidebar_SelectionChanged(NavigationView sender, NavigationViewSelectionChangedEventArgs args)
    {
        if (_buildingSidebar)
        {
            return;
        }
        if (args.SelectedItemContainer?.Tag is SidebarItem item)
        {
            await ViewModel.SelectAsync(item);
        }
    }

    private async void Sidebar_ItemInvoked(NavigationView sender, NavigationViewItemInvokedEventArgs args)
    {
        if (!ReferenceEquals(args.InvokedItemContainer, SignOutItem))
        {
            return;
        }
        var dialog = new ContentDialog
        {
            XamlRoot = XamlRoot,
            Title = "Sign out of Reader?",
            Content = "The server key is removed from this PC. Your articles and feeds stay on the server.",
            PrimaryButtonText = "Sign Out",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Close,
        };
        if (await dialog.ShowAsync() == ContentDialogResult.Primary)
        {
            SignedOut?.Invoke(this, EventArgs.Empty);
        }
    }

    // MARK: Article list

    private async void Refresh_Click(object sender, RoutedEventArgs e) => await ViewModel.ReloadAsync();

    private async void LoadMore_Click(object sender, RoutedEventArgs e) => await ViewModel.LoadMoreAsync();

    private async void ArticleList_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (ArticleList.SelectedItem is ArticleRow row)
        {
            await ViewModel.OpenAsync(row);
        }
    }

    // MARK: Reader

    private async void ViewModel_PropertyChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(ShellViewModel.OpenArticle))
        {
            await ShowArticleAsync();
        }
    }

    private async Task ShowArticleAsync()
    {
        if (ViewModel.OpenArticle is not { } article)
        {
            ReaderPlaceholder.Visibility = Visibility.Visible;
            return;
        }
        ArticleView.Visibility = Visibility.Visible;
        if (!await EnsureWebViewAsync())
        {
            return;
        }
        ReaderPlaceholder.Visibility = Visibility.Collapsed;
        ArticleView.NavigateToString(ReaderHtml.Page(article, ViewModel.OpenArticleSource));
    }

    /// <summary>
    /// Starts the web view once. Windows 11 ships its runtime; a Windows 10 PC
    /// can lack it, and then the reader says what to install.
    /// </summary>
    private async Task<bool> EnsureWebViewAsync()
    {
        if (_webViewReady)
        {
            return true;
        }
        if (_webViewFailed)
        {
            return false;
        }
        try
        {
            await ArticleView.EnsureCoreWebView2Async();
            var core = ArticleView.CoreWebView2;
            // Article text comes from the open web: show it, run nothing in it.
            core.Settings.IsScriptEnabled = false;
            core.Settings.AreDevToolsEnabled = false;
            core.Settings.IsStatusBarEnabled = true;
            core.NavigationStarting += Core_NavigationStarting;
            core.NewWindowRequested += Core_NewWindowRequested;
            _webViewReady = true;
            return true;
        }
        catch (Exception)
        {
            _webViewFailed = true;
            ArticleView.Visibility = Visibility.Collapsed;
            ReaderPlaceholder.Text =
                "Reader shows articles with Microsoft Edge WebView2, which isn't installed on this PC. "
                + "Install the WebView2 Runtime from Microsoft, then start Reader again.";
            ReaderPlaceholder.Visibility = Visibility.Visible;
            return false;
        }
    }

    /// <summary>Links in an article open in the default browser, not in the reader.</summary>
    private async void Core_NavigationStarting(CoreWebView2 sender, CoreWebView2NavigationStartingEventArgs args)
    {
        if (IsWebAddress(args.Uri, out var address))
        {
            args.Cancel = true;
            await global::Windows.System.Launcher.LaunchUriAsync(address);
        }
    }

    private async void Core_NewWindowRequested(CoreWebView2 sender, CoreWebView2NewWindowRequestedEventArgs args)
    {
        args.Handled = true;
        if (IsWebAddress(args.Uri, out var address))
        {
            await global::Windows.System.Launcher.LaunchUriAsync(address);
        }
    }

    private static bool IsWebAddress(string text, out Uri address) =>
        Uri.TryCreate(text, UriKind.Absolute, out address!)
        && (address.Scheme == Uri.UriSchemeHttps || address.Scheme == Uri.UriSchemeHttp);

    private async void OpenInBrowser_Click(object sender, RoutedEventArgs e)
    {
        if (ViewModel.OpenArticle is { } article && IsWebAddress(article.SourceUrl ?? article.Url, out var address))
        {
            await global::Windows.System.Launcher.LaunchUriAsync(address);
        }
    }
}
