using System.Globalization;

namespace Reader.Core.Html;

/// <summary>Dates as the lists and the reader show them.</summary>
public static class DateText
{
    /// <summary>Reads a backend timestamp. One without an offset is UTC.</summary>
    public static DateTimeOffset? Parse(string? value)
    {
        if (string.IsNullOrWhiteSpace(value))
        {
            return null;
        }
        return DateTimeOffset.TryParse(
            value, CultureInfo.InvariantCulture,
            DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out var parsed)
            ? parsed
            : null;
    }

    /// <summary>"5 min ago", "3 hr ago", "Yesterday", then a short date.</summary>
    public static string Relative(DateTimeOffset? when, DateTimeOffset now, CultureInfo? culture = null)
    {
        if (when is not { } date)
        {
            return "";
        }
        var age = now - date;
        if (age < TimeSpan.Zero)
        {
            age = TimeSpan.Zero;
        }
        if (age < TimeSpan.FromMinutes(1))
        {
            return "Just now";
        }
        if (age < TimeSpan.FromHours(1))
        {
            return $"{(int)age.TotalMinutes} min ago";
        }
        if (age < TimeSpan.FromHours(24))
        {
            return $"{(int)age.TotalHours} hr ago";
        }
        if (age < TimeSpan.FromHours(48))
        {
            return "Yesterday";
        }
        var local = date.ToLocalTime();
        var format = local.Year == now.ToLocalTime().Year ? "MMM d" : "MMM d, yyyy";
        return local.ToString(format, culture ?? CultureInfo.CurrentCulture);
    }

    /// <summary>A full date for the reader's byline.</summary>
    public static string Long(DateTimeOffset? when, CultureInfo? culture = null) =>
        when is { } date
            ? date.ToLocalTime().ToString("MMMM d, yyyy", culture ?? CultureInfo.CurrentCulture)
            : "";
}
