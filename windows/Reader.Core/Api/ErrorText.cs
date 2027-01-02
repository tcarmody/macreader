namespace Reader.Core.Api;

/// <summary>Turns a failure into a sentence a person can act on.</summary>
public static class ErrorText
{
    public static string For(Exception error) => error switch
    {
        ApiException { IsUnauthorized: true } =>
            "The server didn't accept the key. Sign out and enter it again.",
        ApiException api =>
            $"The server answered with an error ({(int)api.StatusCode}). Try again in a moment.",
        HttpRequestException =>
            "Reader couldn't reach the server. Check the network connection and try again.",
        TaskCanceledException =>
            "The server took too long to answer. Try again.",
        System.Text.Json.JsonException =>
            "The server sent something Reader couldn't read. The app may need an update.",
        _ => "Something went wrong. Try again.",
    };
}
