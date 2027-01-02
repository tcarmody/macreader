# DataPoints — Mac app decisions and findings

Companion to the shared Mac UI guide,
[datapoints-common/docs/MACUX.md](https://github.com/tcarmody/datapoints-common/blob/main/docs/MACUX.md),
which Composer follows too. That file holds the portable
guidelines; this one holds what's true of *this* app — where things
live, which conventions have already been chosen, and which
experiments were run so they aren't run again.

Read MACUX.md for the rule; read this for how DataPoints applies it.

The Mac app lives at
[app/Reader/Reader/](app/Reader/Reader/).
Deployment target: **macOS 15.7** (Sequoia). The Liquid Glass section
of MACUX.md is forward-looking — adopt it when the target moves to
macOS 26.

---

## Accounts and roles

The Mac app is the curator's, signed in with the backend API key. A reader can
also sign in with Google or GitHub from Settings, AI, Backend Connection, when
no key is set; the key wins when both are present. `AppState.account` holds
the role and the paid features the backend grants (`/auth/status`), and
`AppState.isReaderMode` and `can(_:)` are what views should ask, never the
credential. View as Reader, in the same section, sends `X-Reader-Preview` so
an admin sees the feeds and stories a reader would. Hiding the curator's tools
from a reader is not built yet.

## Where things live

| Surface | Location |
|---|---|
| App entry, all menu bar `commands` | [App/RSSReaderApp.swift](app/Reader/Reader/App/RSSReaderApp.swift) |
| Three-pane shell, `.searchable` | [Views/MainView.swift](app/Reader/Reader/Views/MainView.swift) |
| Sidebar sub-views | [Views/Sidebar/](app/Reader/Reader/Views/Sidebar/) |
| Shared reader (feed + Library) | [Views/Components/ReaderDetailView.swift](app/Reader/Reader/Views/Components/ReaderDetailView.swift) |
| Settings panes | [Views/Settings/](app/Reader/Reader/Views/Settings/) |
| Keyboard chords | [Services/KeyboardShortcutManager.swift](app/Reader/Reader/Services/KeyboardShortcutManager.swift) |
| Reader theme palettes | [Models/ArticleTheme.swift](app/Reader/Reader/Models/ArticleTheme.swift) |

New sidebar surfaces go under `Views/Sidebar/`; new settings panes
under `Views/Settings/`.

## Menu layout

Custom `CommandMenu`s sit between View and Window: **Go, Article,
Feed, Library, Reader**. New feature areas should follow that
pattern rather than overloading the standard menus.

The Article and Feed menus are **already brushing the 10-element
`@CommandsBuilder` cap** and use `Group` wrappers to stay under it.
New items go into a sub-view, not appended at the end — items past
the tenth are silently dropped.

## Keyboard chords

All chords are registered in
[KeyboardShortcutManager.swift](app/Reader/Reader/Services/KeyboardShortcutManager.swift),
including a `KeyboardShortcut` extension for the reader actions.
Taken chords worth knowing before adding one:

```
⇧⌘E Export OPML     ⇧⌘R Refresh      ⇧⌘S Summarize    ⌘R Mark as Read
⌥⌘E Extract         ⌥⇧⌘E Extract with session
⌥⌘R Find Related    ⇧⌘P Send to Composer   ⇧⌘' Quote to Draft
⌥⌘1 Reading Layout  ⌥⌘2 Quoting Layout     ⌥⌘3 Writing Layout
⌥⌘I Show Inspector   ⌃⌘G Group by Story     ⌥⌘] Next Unread
```

The inspector (`.inspector` on the reader, View > Show Inspector, and a
`sidebar.right` toolbar button) shows Summary, Related or Ask beside the
article. It doesn't replace the reader's own sections, and it keeps the
system look: no article theme.

The toolbars carry verbs, and only verbs, about a dozen across the
window. The sidebar has Add and Refresh. The list has one Group and Sort
menu, Next Unread and More; its bulk buttons appear only when more than
one article is selected. The reader has Reader Mode, Summarize, Quote to
Draft, Share, the inspector and More; Mark as Read, Bookmark and Send to
Composer can be added through Customize Toolbar. With the inspector open
the reader's section tabs are hidden, since the inspector shows the same
sections. Each
is also a menu item with a chord. A row in the list is three columns:
unread mark, the publisher's favicon, then the title with the date at the
trailing edge, and the source and status glyphs under it. Compact density
keeps to those two lines; rows are never cards.

View > Group by Story (off by default) folds same-event articles into
one row, the way Mail shows a conversation: the first article in the
section's order leads, with a count and a chevron that lists the rest under it.
The lead is a real article with its own headline; the generated story
label is never shown. Groups come from `GET /digest/story-groups`, asked
for the last eight days in two-day windows (`since` and `until`), since
one detection pass only reads so much text. Older articles stay ungrouped. `StoryThreads` does the
arranging; j/k and the arrow keys skip a collapsed story's hidden rows.

The three layouts (View menu, `ReaderLayout`) are arrangements, not
modes. Reading shows the sidebar, list and reader. Quoting tiles the two apps
at half each: this window moves to the left of the screen and Composer
opens its draft window on the right (`composer://draft?tile=half`,
without switching apps). Writing does the same at a third and two thirds
and switches to the draft. The draft is Composer's; this app has no draft pane.

That file also documents the vim-style single-key navigation set
(`j`/`k`/`n`/`o`/`r`/`u`/`s`/`b`/`g g`/`G`/`/`/`A`/`;`/`'`/`f`).

Summarize and Delete deliberately carry **no** chord in the Reader
menu — ⇧⌘S and ⌘⌫ are already owned by the Article and Library
menus, and one chord gets one owner.

## Reader actions

The eight reader actions (extract, extract with session, log in,
summarize, find related, quote to draft, send to composer, delete) are described
once in
[Models/ReaderAction.swift](app/Reader/Reader/Models/ReaderAction.swift)
— title, icon, section, chord, availability, enablement — and every
surface renders from that list:

- the reader's ellipsis overflow menu
- the Reader menu in the menu bar
- the end-of-article "Actions" panel
- the empty-content state (extraction paths only)

Adding a case to `ReaderAction.all` reaches all of them. Don't
hand-write an action into one surface.

### Quote to Draft

The first step of datapoints-common's `docs/BLUESKY.md`. With text
selected in the article, Reader > Quote to Draft (⇧⌘', also in the
article's context menu) sends the passage to Composer, which appends it
to its current draft as a blockquote cited to the article.

- The selection comes from the article's web view (`selectionchange`,
  reported to `AppState.readerSelection`), so the action is enabled only
  on the Content tab with text selected. Summary and Ask text is SwiftUI
  `Text`, whose selection the app can't read.
- The passage travels as a `composer://quote?text=…&url=…&title=…&item=…`
  link ([ComposerQuoteLink.swift](app/Reader/Reader/Models/ComposerQuoteLink.swift)),
  opened without activating Composer. It does not go through the backend:
  drafts are written only by the Composer on this Mac, and its cloud copy
  refuses draft writes.
- Dragging the selection out of the article does the same without the
  command: the page's `dragstart` handler puts a cited Markdown blockquote
  on the pasteboard (`> lines`, then `— [outlet](link)`), which Composer's
  editor inserts as a formatted quote. Any other app gets the Markdown.
  A dragged quote is not recorded in the draft's Sources; the command is.
- The article is sent to Composer first (the same call as Send to
  Composer) so the draft can list it as a source. If that fails the quote
  still goes, cited by its link.

Availability vs enablement differs by surface on purpose:
unavailable actions are **hidden** in the reader's own menus
(extraction is meaningless for a local PDF) but shown **disabled**
in the menu bar, because a menu bar that reshapes itself is
unlearnable.

## Article themes

The reader theme palettes (Manuscript, Noir, Ember, Forest, Ocean,
Midnight, plus Auto) are the sanctioned exception to MACUX.md's
"system colors only" rule. They must resolve dynamically via
`NSColor(name:dynamicProvider:)` so they still honor appearance
changes, and they need contrast-mode variants. See
[ArticleTheme.swift](app/Reader/Reader/Models/ArticleTheme.swift).

Themes paint the article list and the reader's section and status bars
too (`themedSurface(_:theme:)`), as Composer's do; Auto leaves the system
look alone. They stop there: the title bar, toolbar, sidebar and Settings
keep the system appearance and the user's accent colour. Don't apply a
theme's colours, tint or light/dark choice to the window root.

## Feature symbols

There is no AI mark: no `sparkles`. Each model-backed feature shows the SF
Symbol for what it does, from
[Models/FeatureSymbol.swift](app/Reader/Reader/Models/FeatureSymbol.swift)
(the table is in datapoints-common `docs/UI-LANGUAGE.md`, principle 6).
Where a surface must say that text came from a model, it says so in words
with a quiet "Generated" badge. The web app uses the nearest lucide icon
(`Text` for summaries).

## Text size

Per pane, Composer's model
([App/PaneFontSizes.swift](app/Reader/Reader/App/PaneFontSizes.swift)):
sidebar and list keep their own scale; ⌘= ⌘- ⌘0 act on the last-used
pane. The reader's size is the font size setting, which the same
commands step. Text in a pane takes `.paneFont(_:)`, not `.font(_:)`.

## The briefing look

Chosen Jan 2027 from mockups (a briefing structure with an editorial
feel), inside the list and the reader only:

- **Briefing line** above the article list (`BriefingBar`, `Briefing`):
  the day in the headline face, then unread count, how many sources, and
  the top three topics. Hidden during a search. It is part of the pane,
  not the toolbar.
- **Lead images** trail every row that has one (`featured_image`), at
  comfortable and spacious density. Rows are still rows, never cards.
- **Kicker**: the reader shows the source in small caps, in the theme's
  accent, over the headline.
- **At a glance** (`ReaderGlancePanel`) opens an article that has a
  summary: the one-line summary, the first three key points, the read
  time, a "Generated" badge, and a link to the full summary. No sparkle.

## Typefaces

A **type theme** (`TypeTheme` in DPUI, Settings > Appearance >
Typefaces) pairs a headline face with an article-text face: Front Page
(Libre Franklin over Newsreader, the default), Bulletin, Wire, Standard,
Metro and Paperback. Headlines are list-row titles, the reader's title
and headings inside an article. Everything else (summaries, labels,
controls, window chrome) is untouched. The web app has the same six
under the same ids (`web/src/lib/type-themes.ts`).

The picker's last choice is **Advanced**. Only then do the app typeface
and content typeface pickers show and apply (`AppSettings.customTypefaces`),
and titles follow the app typeface as they did before themes. With a
named theme those two saved choices are kept but unused, so a theme is
never overridden by an older setting.

Settings > Appearance opens with a preview in the chosen colors and
faces, then Colors (the article themes), Typefaces, Article Text, Reader
Mode and Article List. "Theme" alone is not used as a label there, since
it could mean either the colors or the faces.

Under Advanced there is an app typeface (titles, summaries, key points)
and a content typeface (the article's HTML). Besides the faces macOS ships,
both lists offer EB Garamond and Courier Prime, which ship inside DPUI
(`BundledFont`) and are registered at launch in `RSSReaderApp.init`.
The reader is a WKWebView in another process that can't see those, so
`HTMLContentView` adds `BundledFont.fontFaceCSS(for:)` to its styles.

## Sheets in use

Edit Feed, Add to Library, Import OPML, Feature Article, Setup
Wizard, Gmail setup, Newsletter setup, Quick Open, Feed Manager.
Free-floating panels are not used — default to a sheet.

## Search

`.searchable` in
[MainView.swift](app/Reader/Reader/Views/MainView.swift)
owns article and Library search, with `.searchScopes` for the
corpus switch. The standalone
[SearchBar.swift](app/Reader/Reader/Views/Components/SearchBar.swift)
component is retained only for embedded contexts where
`.searchable` can't attach; it must not replace the toolbar search.

Search is always global. Clients must not re-apply a sidebar or
feed filter on top of results — see CLAUDE.md.

## Known state

- **`SettingsView.swift` is >2000 lines** and is a strong candidate
  for splitting into per-tab files when next touched.
- **Accessibility** has roughly 25 `accessibilityLabel` /
  `accessibilityHint` / `accessibilityElement` call sites, mostly
  in the reader and its rows. Coverage is partial; new surfaces
  should ship with them and older ones should gain them when
  touched. `HelpLabel.swift` provides the `.helpLabel(_:)` helper
  that sets `.help` and `.accessibilityLabel` together.

---

# Experiments already run — don't repeat these

## Customize Toolbar: tried and reverted (Sept 2026)

Toolbar customization does **not** persist in this app. It was
implemented, measured, and reverted.

Getting SwiftUI to enable it at all required all three of:

1. every column declaring items under one shared `.toolbar(id:)`;
2. every item a `ToolbarItem(id:)` with a globally unique id — one
   plain `.toolbar { }` anywhere in the window disables
   customization for all of it;
3. no conditionally rendered items — always declared, disabled when
   they don't apply.

With all three in place the toolbar reported
`identifier='datapoints-main-toolbar' cust=true autosave=true`, the
palette opened, and drags worked. But `defaults find` came back
**empty across every domain**, while Finder's own
`NSToolbar Configuration Browser` sat there in the classic format —
so the mechanism works on macOS, SwiftUI simply never writes a
configuration. Customizations vanish on relaunch.

Two costs made keeping it worse than dropping it:

- Rule 3 meant seven state-dependent buttons (delete-selection,
  pin-search, mark-selected, …) could no longer appear when they
  became relevant.
- Four permanently-visible items overflowed the sidebar's 240pt
  toolbar section, which clips silently — Refresh simply vanished
  until the sidebar was widened.

Reverted in `67b3851`. The columns are byte-identical to their
pre-refactor state.

## View menu flicker: mitigated, not fixed

Opening the View menu shows `Show Tab Bar`, `Show All Tabs` and
`Enter Full Screen`, then loses them a moment later. AppKit injects
those (three items plus a separator) when the menu opens; SwiftUI
re-syncs the main menu and they go.

**This is not driven by our state.** Two spikes ruled it out,
measured with a 200ms poller on the View submenu logging only on
change:

1. Every observable read stripped from the `commands` tree — 26
   `.disabled`, 10 conditional shortcuts, 3 dynamic titles, 2
   picker getters. Six opens, six collapses.
2. Plus `@StateObject appState` demoted to a plain `let`, removing
   the App body's blanket `objectWillChange` subscription — which
   is exactly what `@Observable` would give us. Four opens, four
   collapses.

So neither a narrow menu-state object nor migrating `AppState` to
`@Observable` would fix it. The `@Observable` migration may still be
worth doing for app-wide re-render cost — 56 `@Published`
properties currently mean any change re-renders every observing
view — but that's a performance argument, not a fix for this.

**Mitigation shipped:** `NSWindow.allowsAutomaticWindowTabbing =
false` in `applicationDidFinishLaunching`. DataPoints has a single
`WindowGroup` and no document model, so window tabs cost nothing to
give up, and the two tab items plus their separator are then never
injected. AppKit's injection drops from four items to one, measured.

`Enter Full Screen` still flickers. Declaring our own via
`toggleFullScreen(nil)` would survive the re-sync, but AppKit still
injects its copy, so that trades a disappearing item for a
duplicated one. Judged not worth it.

If menus ever become a real product surface — dynamic items built
from data, complex validation, scriptability — the durable answer is
owning the main menu in AppKit (`NSMenu` + `validateMenuItem`)
instead of `.commands`. That's a supported, if non-idiomatic,
approach for a SwiftUI app and would remove this whole class of
problem. It wasn't justified by cosmetic flicker alone.
