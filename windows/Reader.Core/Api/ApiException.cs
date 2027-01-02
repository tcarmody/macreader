using System.Net;

namespace Reader.Core.Api;

/// <summary>The backend answered, but not with success.</summary>
public sealed class ApiException(HttpStatusCode statusCode, string body)
    : Exception($"The server answered {(int)statusCode}.")
{
    public HttpStatusCode StatusCode { get; } = statusCode;

    /// <summary>The response body, for logs. Not shown to the person as is.</summary>
    public string Body { get; } = body;

    /// <summary>The key was missing or wrong.</summary>
    public bool IsUnauthorized =>
        StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden;
}
