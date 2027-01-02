using System.Globalization;
using System.Net.Http.Json;
using System.Text.Json;
using Reader.Core.Models;

namespace Reader.Core.Api;

/// <summary>
/// Talks to the Reader backend. The same hosted backend and the same shared
/// key as the Mac and iPhone apps, so read, saved and Featured state match
/// them with no sync code.
/// </summary>
public sealed class ApiClient
{
    public static readonly Uri DefaultBaseUri = new("https://macreader-production.up.railway.app");

    private static readonly JsonSerializerOptions Json = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.SnakeCaseLower,
    };

    private readonly HttpClient _http;
    private readonly string _apiKey;
    private readonly Uri _baseUri;

    public ApiClient(HttpClient http, string apiKey, Uri? baseUri = null)
    {
        _http = http;
        _apiKey = apiKey;
        _baseUri = baseUri ?? DefaultBaseUri;
    }

    public Task<IReadOnlyList<Feed>> GetFeedsAsync(CancellationToken cancel = default) =>
        GetAsync<IReadOnlyList<Feed>>("/feeds", [], cancel);

    public Task<IReadOnlyList<Article>> GetArticlesAsync(
        ArticleFilter filter, int limit = 100, int offset = 0, CancellationToken cancel = default)
    {
        var query = filter.QueryItems().ToList();
        query.Add(new("limit", limit.ToString(CultureInfo.InvariantCulture)));
        if (offset > 0)
        {
            query.Add(new("offset", offset.ToString(CultureInfo.InvariantCulture)));
        }
        return GetAsync<IReadOnlyList<Article>>("/articles", query, cancel);
    }

    public Task<ArticleDetail> GetArticleAsync(int id, CancellationToken cancel = default) =>
        GetAsync<ArticleDetail>($"/articles/{id.ToString(CultureInfo.InvariantCulture)}", [], cancel);

    /// <summary>Sets an article read or unread. Sets a state, so it is safe to repeat.</summary>
    public async Task MarkReadAsync(int articleId, bool isRead = true, CancellationToken cancel = default)
    {
        var path = $"/articles/{articleId.ToString(CultureInfo.InvariantCulture)}/read";
        using var request = Request(HttpMethod.Post, path, [new("is_read", isRead ? "true" : "false")]);
        using var response = await _http.SendAsync(request, cancel).ConfigureAwait(false);
        await ThrowUnlessSuccessAsync(response, cancel).ConfigureAwait(false);
    }

    private async Task<T> GetAsync<T>(
        string path, IReadOnlyList<KeyValuePair<string, string>> query, CancellationToken cancel)
    {
        using var request = Request(HttpMethod.Get, path, query);
        using var response = await _http.SendAsync(request, cancel).ConfigureAwait(false);
        await ThrowUnlessSuccessAsync(response, cancel).ConfigureAwait(false);
        var value = await response.Content.ReadFromJsonAsync<T>(Json, cancel).ConfigureAwait(false);
        return value ?? throw new JsonException($"The server sent nothing for {path}.");
    }

    private HttpRequestMessage Request(
        HttpMethod method, string path, IReadOnlyList<KeyValuePair<string, string>> query)
    {
        var builder = new UriBuilder(new Uri(_baseUri, path));
        if (query.Count > 0)
        {
            builder.Query = string.Join("&", query.Select(item =>
                $"{Uri.EscapeDataString(item.Key)}={Uri.EscapeDataString(item.Value)}"));
        }
        var request = new HttpRequestMessage(method, builder.Uri);
        request.Headers.Add("X-API-Key", _apiKey);
        return request;
    }

    private static async Task ThrowUnlessSuccessAsync(HttpResponseMessage response, CancellationToken cancel)
    {
        if (response.IsSuccessStatusCode)
        {
            return;
        }
        var body = await response.Content.ReadAsStringAsync(cancel).ConfigureAwait(false);
        throw new ApiException(response.StatusCode, body);
    }
}
