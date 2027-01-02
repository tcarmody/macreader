using Microsoft.UI.Xaml;

namespace Reader.WinApp;

public partial class App : Application
{
    private Window? _window;

    public App()
    {
        // An unpackaged app's web view would otherwise keep its data beside
        // the .exe, which fails when the app sits in a read-only folder.
        var webViewData = Path.Combine(AppFolders.LocalData, "WebView2");
        Directory.CreateDirectory(webViewData);
        Environment.SetEnvironmentVariable("WEBVIEW2_USER_DATA_FOLDER", webViewData);

        InitializeComponent();
        UnhandledException += (_, e) => CrashLog.Write(e.Exception);
    }

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        _window = new MainWindow();
        _window.Activate();
    }
}

internal static class AppFolders
{
    /// <summary>%LOCALAPPDATA%\Reader: caches and the web view's profile.</summary>
    public static string LocalData { get; } = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Reader");
}

/// <summary>
/// The last crash, at %LOCALAPPDATA%\Reader\crash.log, so a failure on a PC
/// with no debugger can still be read afterwards.
/// </summary>
internal static class CrashLog
{
    public static string Path { get; } = System.IO.Path.Combine(AppFolders.LocalData, "crash.log");

    public static void Write(Exception error)
    {
        try
        {
            Directory.CreateDirectory(AppFolders.LocalData);
            File.WriteAllText(Path, $"{DateTimeOffset.Now:u}\n{error}\n");
        }
        catch (IOException)
        {
        }
        catch (UnauthorizedAccessException)
        {
        }
    }
}
