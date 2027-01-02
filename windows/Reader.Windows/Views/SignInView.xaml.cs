using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Reader.Core.Api;
using Reader.Core.ViewModels;

namespace Reader.WinApp.Views;

public sealed partial class SignInView : UserControl
{
    public SignInView(SignInViewModel viewModel)
    {
        ViewModel = viewModel;
        InitializeComponent();
        Loaded += (_, _) => KeyBox.Focus(FocusState.Programmatic);
    }

    public SignInViewModel ViewModel { get; }

    /// <summary>Raised with the signed-in client once the key is accepted and saved.</summary>
    public event EventHandler<ApiClient>? SignedIn;

    private void KeyBox_PasswordChanged(object sender, RoutedEventArgs e) =>
        ViewModel.Key = KeyBox.Password;

    private async void KeyBox_KeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (e.Key == global::Windows.System.VirtualKey.Enter)
        {
            e.Handled = true;
            await SignInAsync();
        }
    }

    private async void SignIn_Click(object sender, RoutedEventArgs e) => await SignInAsync();

    private async Task SignInAsync()
    {
        var client = await ViewModel.SignInAsync();
        if (client is not null)
        {
            SignedIn?.Invoke(this, client);
        }
        else if (ViewModel.HasError)
        {
            KeyBox.Focus(FocusState.Programmatic);
            KeyBox.SelectAll();
        }
    }
}
