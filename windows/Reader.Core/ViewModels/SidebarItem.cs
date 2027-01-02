using CommunityToolkit.Mvvm.ComponentModel;
using Reader.Core.Models;

namespace Reader.Core.ViewModels;

/// <summary>A sidebar entry: one of the fixed lists, or a feed.</summary>
public sealed partial class SidebarItem(ArticleFilter filter, string title, int count = 0) : ObservableObject
{
    public ArticleFilter Filter { get; } = filter;
    public string Title { get; } = title;

    /// <summary>Unread articles, shown as the entry's badge. Zero shows none.</summary>
    [ObservableProperty]
    private int _count = count;
}
