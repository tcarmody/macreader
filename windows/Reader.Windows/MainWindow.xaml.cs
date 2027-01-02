using Microsoft.UI.Composition.SystemBackdrops;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media;
using Reader.Core.Api;
using Reader.Core.ViewModels;
using Reader.WinApp.Services;
using Reader.WinApp.Views;

namespace Reader.WinApp;

/// <summary>The one window: the sign-in screen until there is a key, then the reader.</summary>
public sealed partial class MainWindow : Window
{
    private readonly HttpClient _http = new() { Timeout = TimeSpan.FromSeconds(30) };
    private readonly IKeyStore _keys = new CredentialStore();

    public MainWindow()
    {
        InitializeComponent();
        Title = "Reader";
        _http.DefaultRequestHeaders.UserAgent.ParseAdd("Reader-Windows/0.1");

        AppWindow.Resize(new global::Windows.Graphics.SizeInt32(1360, 860));
        var icon = Path.Combine(AppContext.BaseDirectory, "Assets", "Reader.ico");
        if (File.Exists(icon))
        {
            AppWindow.SetIcon(icon);
        }

        // Mica is a Windows 11 material. Windows 10 gets the plain page color.
        if (MicaController.IsSupported())
        {
            SystemBackdrop = new MicaBackdrop();
        }
        else
        {
            Root.Background = (Brush)Application.Current.Resources["ApplicationPageBackgroundThemeBrush"];
        }

        // The build's launch check sets this to open the reader with no key
        // and no server, so both screens are loaded once before a release.
        if (Environment.GetEnvironmentVariable("READER_LAUNCH_CHECK") == "reader")
        {
            ShowReader(new ApiClient(_http, "launch-check", new Uri("http://127.0.0.1:9")));
            return;
        }

        var key = _keys.Load();
        if (string.IsNullOrEmpty(key))
        {
            ShowSignIn();
        }
        else
        {
            ShowReader(new ApiClient(_http, key));
        }
    }

    private void ShowSignIn()
    {
        var view = new SignInView(new SignInViewModel(key => new ApiClient(_http, key), _keys));
        view.SignedIn += (_, client) => ShowReader(client);
        Show(view);
    }

    private void ShowReader(ApiClient client)
    {
        var view = new ShellView(new ShellViewModel(client));
        view.SignedOut += (_, _) =>
        {
            _keys.Delete();
            ShowSignIn();
        };
        Show(view);
    }

    private void Show(UIElement view)
    {
        Root.Children.Clear();
        Root.Children.Add(view);
    }
}
