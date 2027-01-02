using CommunityToolkit.Mvvm.ComponentModel;
using Reader.Core.Html;
using Reader.Core.Models;

namespace Reader.Core.ViewModels;

/// <summary>One row of the article list.</summary>
public sealed partial class ArticleRow : ObservableObject
{
    public ArticleRow(Article article, string source, DateTimeOffset now)
    {
        Article = article;
        Title = ReaderHtml.PlainText(article.Title);
        Source = source;
        Preview = ReaderHtml.PlainText(
            article.Brief ?? article.KeyPoints?.FirstOrDefault() ?? article.SummaryShort ?? "");
        Date = DateText.Relative(DateText.Parse(article.PublishedAt ?? article.CreatedAt), now);
        _isRead = article.IsRead;
    }

    public Article Article { get; }
    public int Id => Article.Id;
    public string Title { get; }
    public string Source { get; }
    public string Preview { get; }
    public string Date { get; }
    public bool HasPreview => Preview.Length > 0;
    public bool IsFeatured => Article.IsFeatured;
    public bool IsSaved => Article.IsBookmarked;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsUnread))]
    [NotifyPropertyChangedFor(nameof(AccessibleName))]
    private bool _isRead;

    public bool IsUnread => !IsRead;

    /// <summary>What a screen reader says for the row: state first, then the headline and source.</summary>
    /// <summary>List views name a row for screen readers by this.</summary>
    public override string ToString() => AccessibleName;

    public string AccessibleName
    {
        get
        {
            var parts = new List<string>();
            if (IsUnread)
            {
                parts.Add("Unread");
            }
            if (IsFeatured)
            {
                parts.Add("Featured");
            }
            parts.Add(Title);
            parts.Add(Source);
            if (Date.Length > 0)
            {
                parts.Add(Date);
            }
            return string.Join(", ", parts.Where(part => part.Length > 0));
        }
    }
}
