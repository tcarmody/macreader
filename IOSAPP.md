# Reader for iOS: decisions and findings

Companion to [MACAPP.md](MACAPP.md). That file holds what is true of the Mac
app; this one holds what is true of the iPhone and iPad app. The plan it is
being built from is the "Reader for iOS: plan" document in the Data Points
project.

## What it is

A native SwiftUI app for one person, the curator. It signs in to the hosted
backend with the same API key as the Mac app, so it is the same backend user:
read, saved and Featured state match the Mac with no sync code. Casual readers
use the web app.

Reading and curating are in scope. Setting up and administering the reader
(feed management beyond adding a feed, OPML, newsletter and Gmail setup, AI
provider keys, statistics, the local backend) stays on the Mac, as does Quote
to Draft, because Composer has no iOS app.

## Where things live

| Surface | Location |
|---|---|
| App type, sign-in gate | [Reader/iOS/ReaderMobileApp.swift](app/Reader/Reader/iOS/ReaderMobileApp.swift) |
| Sign-in | [Reader/iOS/MobileSignInView.swift](app/Reader/Reader/iOS/MobileSignInView.swift) |
| Split view shell, settings sheet | [Reader/iOS/MobileShellView.swift](app/Reader/Reader/iOS/MobileShellView.swift) |
| Sidebar | [Reader/iOS/MobileSidebarView.swift](app/Reader/Reader/iOS/MobileSidebarView.swift) |
| Article list and row | [Reader/iOS/MobileArticleListView.swift](app/Reader/Reader/iOS/MobileArticleListView.swift) |
| Reader | [Reader/iOS/MobileReaderView.swift](app/Reader/Reader/iOS/MobileReaderView.swift) |
| Article web view | [Reader/iOS/MobileHTMLView.swift](app/Reader/Reader/iOS/MobileHTMLView.swift) |
| Entry point, Xcode project file, icon | [ReaderiOS/](app/Reader/ReaderiOS/) |

## How it is built

One module, two platforms. All of the app's code is the `ReaderKit` library
target of the package in `app/Reader/`. Mac-only files are wrapped in
`#if os(macOS)`, and every file under `Reader/iOS/` in `#if os(iOS)`. The
models, `APIClient`, `AppState`, the Keychain and the caches are shared as they
are. Nothing changed access level, and only the two app types
(`RSSReaderApp`, `ReaderMobileApp`) are `public`.

An iOS app can't be built by SwiftPM alone, so `ReaderiOS/project.yml`
describes a small Xcode project whose app target holds `main.swift` and the
asset catalog and links `ReaderKit`. XcodeGen generates the project; it is not
checked in.

```bash
make ios        # generate the project and build for the Simulator
make ios-run    # ...then install and launch in the "iPhone 17" simulator
make ios-clean
```

These need Xcode, an iOS Simulator runtime and XcodeGen
(`brew install xcodegen`). Cloud sessions run Linux and can't compile any of
this, so iOS changes are built on a Mac.

## Conventions chosen

- **Minimum iOS 26.** Only the curator installs it, so there is one design
  language to build for.
- **Names follow the Mac app:** Featured, Saved, Summary, Ask, Generated. No
  sparkle glyph.
- **Themes color the reading surface, not the bars.** The reader sets the
  palette's appearance on its own content, never with
  `preferredColorScheme`, which would restyle the whole app.
- **One stylesheet.** `Models/ReaderHTML.swift` is the article CSS for both
  platforms' web views.
- **New iOS views are new files under `Reader/iOS/`.** A Mac view is shared
  only when it compiles on both without `#if` in its body.
- **The sign-in check calls `/feeds`,** because `/status` is public and
  would accept any key.

## Known state

- Read-only so far: browse, read, pull to refresh. Mark read, save, Feature,
  search, Summarize, Ask and the Library come in later steps. Opening an
  article still marks it read when that setting is on, since `AppState` does
  that for both apps.
- The backend address is not editable; the app uses the hosted backend that
  `APIClient` defaults to.
- In shared `AppState`, copy, share, Open in Composer, file import, background
  refresh and the badge are fenced off on iOS and do nothing yet.
- The app icon is the Mac icon's 1024 px image, which has transparency. The
  App Store wants an opaque icon.
- Installed on a phone with a free Apple Account, the app stops opening after
  7 days and is reinstalled from Xcode. TestFlight needs the paid developer
  program.
