# Reader for Windows: decisions and findings

Companion to [MACAPP.md](MACAPP.md) and [IOSAPP.md](IOSAPP.md). This file holds
what is true of the Windows app. The plan it is being built from is the
"Reader on Windows and Android, Composer on Windows" document in the Data
Points project.

## What it is

A native Windows app for the curator, written in C# with WinUI 3 (Windows App
SDK 2). Like the iPhone app, it signs in to the hosted backend with the same
API key as the Mac app, so it is the same backend user and read, saved and
Featured state match with no sync code. It has no local backend.

The first step is read-only: sign in, the sidebar (All Articles, Unread,
Saved, Featured, feeds), the article list, and the reader. Opening an article
marks it read. Everything else in MACAPP.md is still to come.

## Where things live

| Surface | Location |
|---|---|
| API client, models, view models, the article page | [windows/Reader.Core/](windows/Reader.Core/) |
| Tests for the above | [windows/Reader.Core.Tests/](windows/Reader.Core.Tests/) |
| App entry, window, crash log | [windows/Reader.Windows/App.xaml.cs](windows/Reader.Windows/App.xaml.cs), [MainWindow.xaml.cs](windows/Reader.Windows/MainWindow.xaml.cs) |
| Sign-in | [windows/Reader.Windows/Views/SignInView.xaml](windows/Reader.Windows/Views/SignInView.xaml) |
| Sidebar, article list, reader | [windows/Reader.Windows/Views/ShellView.xaml](windows/Reader.Windows/Views/ShellView.xaml) |
| Key storage (Credential Manager) | [windows/Reader.Windows/Services/CredentialStore.cs](windows/Reader.Windows/Services/CredentialStore.cs) |
| Build job | [.github/workflows/windows.yml](.github/workflows/windows.yml) |

## How it is built

Two layers. `Reader.Core` is plain .NET 10 with no Windows dependency: the API
client, the models, the view models and the HTML for the article page. It
compiles and its tests run on any OS, a Linux cloud session included:

```bash
dotnet test windows/Reader.Core.Tests
```

`Reader.Windows` is the WinUI 3 app. It holds XAML, the web view and Windows
services, and as little logic as possible, because it compiles only on
Windows. Every change to it is checked by the "Reader for Windows" job on
GitHub Actions, which also starts the app at each of its two screens and
fails if it exits or writes a crash log. On a Windows PC with the .NET 10 SDK:

```powershell
dotnet publish windows/Reader.Windows -c Release -r win-x64 -p:Platform=x64 -o publish/Reader-x64
publish\Reader-x64\Reader.exe
```

Use `-r win-arm64 -p:Platform=ARM64` for Windows on ARM.

The app is unpackaged and self-contained: the published folder runs with
nothing else installed, and there is no installer yet. The job keeps each
build as a download, `Reader-x64` and `Reader-arm64`.

## Conventions chosen

- **Windows 10 1809 is the minimum**, and Windows 11 is the target look. Mica
  is used where Windows has it; Windows 10 gets the plain page color.
- **Names follow the Mac app:** Featured, Saved, Summary. Controls, icons and
  shortcuts follow Windows (Fluent controls, Ctrl in place of Command, F5 to
  refresh).
- **The article page is built in `ReaderHtml`**, with the Mac and iPhone
  apps' stylesheet. The page forbids scripts through its own content policy,
  and the web view has scripts turned off as well. Links open in the default
  browser.
- **The key lives in Credential Manager** as the generic credential
  "Reader: backend key". Signing out deletes it.
- **The sign-in check calls `/feeds`,** because `/status` is public and would
  accept any key.
- **No uncertain resource keys in XAML.** A missing style or brush is a crash
  at launch that the compiler can't see; the launch check exists to catch it.

## Known state

- Nobody has yet seen the app run on a PC; the first build is checked only by
  the build job's launch check.
- `READER_LAUNCH_CHECK=reader` opens the reader with no key against an
  address nothing answers on. It exists for the build job.
- A crash writes `%LOCALAPPDATA%\Reader\crash.log`.
- The web view needs the WebView2 Runtime. Windows 11 ships it; on Windows 10
  it arrives with Microsoft Edge, and the reader says so when it is missing.
- Bundled reading faces and type themes, search, Featured, Save, Ask, the
  Library, settings, notifications and site sign-in are not built.
