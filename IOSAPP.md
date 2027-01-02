# Reader for iOS: decisions and findings

Companion to [MACAPP.md](MACAPP.md). That file holds what is true of the Mac
app; this one holds what is true of the iPhone and iPad app. The plan it is
being built from is the "Reader for iOS: plan" document in the Data Points
project.

## What it is

A native SwiftUI app, built first for one person, the curator. The curator
signs in to the hosted backend with the same API key as the Mac app, so it is
the same backend user: read, saved and Featured state match the Mac with no
sync code.

Since January 2027 a reader can sign in too, with Google or GitHub (decided
Jan 2, 2027: reader mode is for other people, with a View as Reader switch for
the curator). The sign-in screen offers both ways in. A reader's session token
sits in the Keychain beside the key (`BackendCredential`), the backend says
what the account may do (`AccountStatus`, from `/auth/status`), and
`AppState.isReaderMode` and `can(_:)` are what views should ask. Settings has
View as Reader for an admin. The reader layout itself, hiding the curator's
tools, is not built yet: a reader who taps one gets the backend's refusal.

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

- **Titles are decoded without the HTML importer on iOS.** `htmlDecoded`
  used `NSAttributedString`'s importer, which on iOS runs WebKit on a nested
  run loop. Called from a list row, that re-entered SwiftUI mid-update and
  aborted the app on any title with an entity. iOS uses
  `decodingHTMLEntities()`; the Mac keeps the importer.
- **The reader's top edge is a hard scroll edge**
  (`scrollEdgeEffectStyle(.hard, for: .top)`). A visible toolbar background
  has no effect on iOS 26, and the soft edge left the headline legible
  behind the buttons.

- **The Simulator build is signed ad hoc, not unsigned.** Unsigned, the app
  has no application identifier and every Keychain call fails with -34018,
  so sign-in could not save the key. Found on the first real sign-in.

- Reading actions are in: mark read or unread and save (swipe, context menu,
  reader toolbar), Mark All as Read, share, Generate Summary, and the
  reading settings.
- Curation is in: Feature with an optional note, edit the note, Remove from
  Featured (`iOS/MobileFeatureSheet.swift`, opened through the shared
  `featureFlowArticle`), search, and pinning or unpinning a search.
- Ask is in (`iOS/MobileAskView.swift`): a sheet from the reader's toolbar,
  on the same conversation the Mac shows. It calls the chat API directly,
  as the Mac's section does.
- The Library is in (`iOS/MobileLibraryViews.swift`): browse, read, add a
  link, mark read, save, delete, summarize and Ask. Uploading files, and
  the type filter and sort menu, are not. The shell swaps the list and
  reader columns on `showLibrary`, and sets the new filter before
  `deselectLibrary()`, which otherwise falls back to All Articles.
- Offline reading: the API client saves the last good reply to each GET
  (`Services/OfflineResponseCache.swift`, in Caches, 14 days, cleared at
  sign-out) and answers from it when the backend can't be reached. Replies
  are stored as sent and decoded the usual way. Health, search, the digest
  and chat are never saved. So a list or article opened once can be opened
  again without a network. The first 60 articles of each list that loads
  are also fetched ahead, one at a time, skipping any saved in the last
  day (`saveArticlesForOffline`); background refresh does the same for
  Unread and All. Not in Low Data Mode, and not for search results. An
  article with no saved copy says so in the reader instead of an alert. Launching
  offline shows the saved copies under an "Offline" bar and checks every
  15 seconds until the backend answers. Read and saved states set offline
  (mark read or unread, save, Mark All as Read) show at once and wait in
  Application Support (`Services/OfflineChanges.swift`, one state per
  article and field, the latest wins). They are sent when the backend
  answers again, before the lists reload (`syncOfflineChanges`). Saving
  is a toggle on the backend, so a sync toggles, reads the reply, and
  toggles back if it landed wrong. Other changes made offline (Featured,
  the Library, Ask) still fail with a message. The Mac client has no
  cache and no queue.
- Extract and site login: the reader's More menu has the Mac's three
  actions under the same names. Extract Article asks the backend to fetch
  the text. Log in to Site… opens the article in a browser sheet
  (`iOS/MobileSiteLoginView.swift`) whose cookies stay in the app's own
  store; Done extracts with that session. Extract with App Session loads
  the page in a hidden web view on the device with those cookies and sends
  the HTML to the backend (`AuthenticatedFetcher`, now shared with the
  Mac). On iOS both web views name themselves mobile Safari, so a site
  sees one browser for the sign-in and the fetch. Signing out of Reader
  clears the site cookies. Feed articles only, as on the Mac.
- Background refresh (`iOS/MobileBackgroundRefresh.swift`): when iOS gives
  the app a turn, it loads the feeds and the first page of All Articles
  and Unread, which the offline cache saves. Scheduled each time the app
  leaves the screen, no sooner than an hour later; iOS decides when. The
  task identifier and the `fetch` background mode are in
  `ReaderiOS/Info.plist`, which Xcode merges with the generated keys. It
  does not ask the backend to refresh feeds, and sends no notifications.
- Share extension (`ReaderiOS/Share/`, target `ReaderShare`, bundle id
  `com.tcarmody.Reader.Share`): "Reader" in another app's share sheet
  saves the link to the Library with a summary. It is its own small code,
  not ReaderKit: one Keychain read and one request. It reads the key the
  app saved through the app's own Keychain group
  (`$(AppIdentifierPrefix)com.tcarmody.Reader` in its entitlements), so
  the app needs no change and nobody signs in twice. That prefix is the
  developer team, so the extension finds the key only in builds made with
  `IOS_TEAM` set; without it the extension builds and says to sign in.
- `make ios-device` builds for an iPhone or iPad, signed with `IOS_TEAM`;
  with `IOS_DEVICE` set it builds for that device, which is what registers
  it with the team, and `make ios-device-run` installs and starts it.
  Setting `IOS_TEAM` for a Simulator build changes the app's Keychain
  prefix, so the first such build asks for sign-in once more.
- The summary card, the summary prompt and the article body are shared by
  both readers (`iOS/MobileReaderParts.swift`).
- **Search is global,** as on the Mac, and debounced in the list view. Pull
  to refresh during a search runs the search again.
- **The shell runs a pinned search when it is selected.** On the Mac the
  sidebar view does that, so `openSavedSearch` alone only selects it.
- **Mark All as Read covers the unread articles the list has loaded,** and
  says how many. It does not reach articles further down that were never
  fetched.
- **Appearance settings are kept per device** (`saveLocalSettings`), as on
  the Mac. "Mark as read on open" is the backend's setting, so changing it
  on iOS changes it for the Mac too.
- Sharing uses SwiftUI's `ShareLink` in the views. The shared `AppState`
  share and copy functions stay Mac-only.
- Action failures show in one alert on the shell, fed by `AppState.error`
  through `performAction` (`iOS/MobileArticleActions.swift`).
- The backend address is not editable; the app uses the hosted backend that
  `APIClient` defaults to.
- In shared `AppState`, copy, Open in Composer, file import, background
  refresh and the badge are fenced off on iOS and do nothing yet.
- The app icon is the Mac icon's 1024 px image, which has transparency. The
  App Store wants an opaque icon.
- Installed on a phone with a free Apple Account, the app stops opening after
  7 days and is reinstalled from Xcode. TestFlight needs the paid developer
  program.
