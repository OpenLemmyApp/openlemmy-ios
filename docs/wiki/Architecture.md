# Architecture

## Two layers

```
OpenLemmy/                  the app: SwiftUI only
  App/                      OpenLemmyApp, AppModel, TorModel, NSFWPrefs, AccountSwitcher
  Components/               shared views: RemoteImage, MarkdownView, ImageViewer, Glass, …
  Features/<Area>/          one folder per area (Feed, Post, Home, Messages, Moderation, …)
  Resources/                icons, licences, privacy manifest
  Localizable.xcstrings     every string, English and Turkish
OpenLemmyKit/               Swift package, no UI
  Sources/OpenLemmyKit/
    API/                    LemmyClient protocol, LemmyConnector, V3/, V4/
    Accounts/               Account list, Keychain token store, saved drafts
    Instances/              InstanceDirectory (suggested instances)
    Markdown/               block parser, SafeLinks
    Media/                  ImagePreparation (EXIF stripping, resizing)
    Messages/               ChatArchive (encrypted message store)
    Models/                 version-independent models and the logic around them
    Networking/             HTTPClient, guards, ImagePipeline, VideoStore, third-party APIs
    Utilities/              JSON helpers, LemmyLink
  Sources/OpenLemmyTor/     TorService, bridges, built-in bridge lines
  Tests/OpenLemmyKitTests/  about 300 tests
  Vendor/                   CTor and CPT xcframeworks (built locally, not in git)
```

**Why two layers:** anything that can be tested without a screen lives in the kit. That covers
parsing, models, storage, encryption and network guards. The kit's tests run in seconds on
macOS, while UI tests in a simulator are slow and flaky. A second client, such as PieFed,
would also only need a new adapter in the kit.

## `AppModel`: the app-wide state

`OpenLemmy/App/AppModel.swift` is an `@Observable` class created once in `OpenLemmyApp` and
put into the environment. It owns:

- **`phase`**: `.launching` (no screen yet), `.onboarding` (no account) or `.ready`.
- **`accounts`**: the saved accounts (`AccountList`, in UserDefaults) and the active one.
  Tokens are in the Keychain, not in this list.
- **`client`**: an `any LemmyClient` for the active account, and its `instance` and `me`
  (`MyUser`: follows, blocks, moderated communities, settings).
- **`connector`**: the `LemmyConnector` for the current network. It is replaced whenever
  the network changes (Tor on or off), with the old session cancelled. `networkID` goes up at
  the same time, so screens that key their tasks on it reload over the new route.
- **Counters** that tell screens to reload: `feedSettingsVersion`, `unread`,
  `moderationCounts`.
- **Account actions**: `login`, `signUp`, `signIn(with: OAuth)`, `addGuest`,
  `changePassword`, `signOut`, `deleteActiveAccount`.
- **Blocks and follows**, so every list hides a blocked person or community at once:
  `isHidden(_:)`, `block`, `unblock`, `follow`.
- **NSFW policy**: the account's own switches combined with the app's `NSFWPrefs`.

### Start-up order

1. `init` reads the accounts and the Tor switch. With Tor on, the network starts as
   `.blocked`, so nothing at all can go out yet.
2. `ImagePipeline`, `VideoStore`, `RedGifs`, `OpenMeteo` and `ProjectDocuments` are configured
   with the same network. **Every service that touches the network gets its session from
   here.** That is how Tor covers pictures and videos too.
3. `forgetRemovedAccounts()` deletes Keychain tokens and message archives of accounts that
   are no longer in the list, for example after a crash during sign-out. It
   does nothing when the list is empty, so a list that could not be read costs no logins.
4. `start()` → `startSession()`: with Tor on, this waits until `TorModel` reports ready
   (see `networkChanged`).
5. `refreshSession()` re-reads the instance and the user. It also notices when an instance
   moved from 0.19 to 1.0 and switches to the v4 client. If the account or token changed while
   it was loading, the result is thrown away, so the app never goes back to an old token.

## Navigation

- `MainTabView` has four tabs: **Home**, **Messages**, **Inbox** and **You**. Holding the You
  tab opens the account switcher (`AccountSwitcher`, `TabBarLongPress`). Slide up to an
  account and let go to switch to it.
- Every tab has its own `NavigationStack` with a path of `HomeRoute` values
  (`Features/Home/HomeModel.swift`). One enum covers every page (post, community, person,
  conversation, search, modlog, admin pages and so on), and `homeRouteDestinations()` maps
  each case to its view. Any view can push a route through `RouteOpener` from the environment,
  without a `NavigationLink`, which would draw a disclosure arrow in list rows.
- `HomeModel` is shared by Home, the side menu and the tab bar. It tells lists about changes
  made elsewhere: `postChanged`, `commentChanged`, `banChanged`, `communityChanged` and
  `contentRestored`. A vote cast on a post page then shows in the feed behind it.
- Sheets that list rows ask for (edit, report, remove, ban, votes, warn, purge) are presented
  by the list, not the row (`rowSheets()`). A sheet presented from inside a row takes on that
  row's styling, and its form footers come out as white rows.

## Patterns used throughout

- **Optimistic updates with rollback.** Votes, saves, hides and read state change on screen
  first. If the server refuses, the old state comes back (`FeedModel.vote`,
  `InboxModel.setRead`).
- **Generation counters.** Paged lists bump a counter on every reload, so a slow page from an
  older filter or query is dropped (`PagedListModel`, `ExploreCommunitiesModel`,
  `InboxModel`).
- **Debounced search.** Searches wait for a pause in typing, and each search takes the query
  it was started for as a parameter. Read inside the task, the query could miss the last
  letter typed.
- **Page loads outside the row's task.** `loadMoreIfNeeded` is called by a row as it appears.
  When scrolling fast, the row is gone before the page arrives and its task is cancelled. So
  the page is loaded apart from it, and the next one can still be asked for.
- **Cancelled is not an error.** `Error.displayMessage` returns nil for a request cancelled
  because nobody waits for it any more.
- **"The answer may be lost."** When a request that changes something (password, 2FA, delete
  upload, sign-up) fails with a transport or decoding error, the app does not claim it failed.
  It re-reads the state, or says the change may have happened.
- **Debug hooks only in debug builds.** Launch arguments such as `-OpenLemmyDebugProfile` and
  `-OpenLemmyDebugRemoved` are inside `#if DEBUG`.

## Look and feel

- `Components/Glass.swift`: `glassBackground(in:)` uses Liquid Glass on iOS 26 and a
  material before that. `GlassIconButton` and `topBar` are in the same file.
- `AppAccent`: the accent colour chosen in Settings → App. The default is white in dark mode
  and black in light mode. `AccentProminentButtonStyle` picks black or white text so it
  reads on any accent. Switches stay green when the accent is light.
- `PlainSheet`: sheets on pure black or white instead of grey glass ("glass under text tires
  the eyes").
- `minimizesTabBarOnScroll`: on iOS 26 the tab bar shrinks while reading down. `HomeModel.showTabBar`
  brings it back on scrolling up, as other apps do.
