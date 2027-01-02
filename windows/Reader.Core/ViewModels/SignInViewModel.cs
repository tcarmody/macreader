using CommunityToolkit.Mvvm.ComponentModel;
using Reader.Core.Api;

namespace Reader.Core.ViewModels;

/// <summary>
/// Signing in with the backend key. The key is checked against
/// <c>/feeds</c>, because <c>/status</c> is public and would accept any key.
/// </summary>
public sealed partial class SignInViewModel(Func<string, ApiClient> makeClient, IKeyStore keys) : ObservableObject
{
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CanSignIn))]
    private string _key = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CanSignIn))]
    private bool _isChecking;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasError))]
    private string _errorMessage = "";

    public bool HasError => ErrorMessage.Length > 0;
    public bool CanSignIn => !IsChecking && Key.Trim().Length > 0;

    /// <summary>Checks the key and saves it. Returns the signed-in client, or null with <see cref="ErrorMessage"/> set.</summary>
    public async Task<ApiClient?> SignInAsync()
    {
        if (!CanSignIn)
        {
            return null;
        }
        var key = Key.Trim();
        IsChecking = true;
        ErrorMessage = "";
        try
        {
            var client = makeClient(key);
            await client.GetFeedsAsync();
            keys.Save(key);
            Key = "";
            return client;
        }
        catch (ApiException error) when (error.IsUnauthorized)
        {
            ErrorMessage = "That key wasn't accepted. Check it and try again.";
            return null;
        }
        catch (Exception error)
        {
            ErrorMessage = ErrorText.For(error);
            return null;
        }
        finally
        {
            IsChecking = false;
        }
    }
}
