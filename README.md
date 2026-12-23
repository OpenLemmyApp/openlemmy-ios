# OpenLemmy

A native iOS client for [Lemmy](https://join-lemmy.org), the federated link aggregator. It aims to feel familiar to people coming from Reddit while keeping Lemmy's federated model front and centre.

> OpenLemmy is an independent project and is not made by the Lemmy developers.

## Status

Early development (v0.1). Working today:

- Works with both **Lemmy 0.19 (API v3)** and **Lemmy 1.0+ (API v4)**; the version is detected per instance
- Instance suggestions with live sign-up mode and activity, guest browsing, sign-up, sign-in with two-factor codes, password reset by email
- Multiple accounts, tokens kept in the Keychain
- Feed with Subscribed / Local / All, every sort including Top windows, cursor paging
- Card-style posts, image previews, link cards, NSFW blur, voting and saving
- GIFs play in place; video files play inside the post after a tap, starting muted; Imgur `.gifv` too, and RedGifs if turned on in the NSFW settings
- Post view with a collapsible comment tree and on-demand loading of deep replies
- Lemmy Markdown: quotes, lists, code, spoilers, inline images
- Guests are asked to sign in when they try to vote, post or comment
- Writing: comments and replies, new posts (link, image or text) with a community picker, Markdown preview, editing and deleting your own posts and comments; on Lemmy 1.0, picking the community's post tags
- Image upload to your own instance, with location and camera metadata removed first
- My uploads: every picture you have on your instance, with a way to delete it
- Backup: save settings, follows, saved items and blocks to a file, and restore all or some of it on any account
- Display settings from your account: hide vote counts or profile pictures, collapse comments by bots; blocked keywords on Lemmy 1.0
- On Lemmy 1.0: private notes about people, notification settings per post and community, invite links
- Moderating: a report queue, removing and restoring with a reason, locking posts and comment threads, pinning, community bans with a length, seeing who voted, marking your comments as a moderator's; make, edit, delete and hand over communities, and manage their moderators
- On Lemmy 1.0 also: warnings, post tags (make them, and change any post's tags and NSFW mark), private communities with join requests, and reporting a whole community to the admins
- Running an instance, for admins: sign-up applications, instance bans, purging, reports about messages and communities, removing communities, instance settings with icon and banner, taglines, custom emojis, blocked and allowed instances, admins, and every uploaded image
- Sign in with the services an instance offers (OAuth, Lemmy 1.0), in a private in-app browser
- Connect over Tor, built into the app: switch it on from the welcome screen or Settings; nothing is sent until Tor is connected
- Tor bridges where Tor is blocked: Snowflake, Tor Browser's built-in obfs4 bridges, or your own
- A post opens on a page of its own, its picture edge to edge (tap it, or a picture in the text or a comment, to zoom full screen); swipe up for the next post in the list, and open the comments from the comment button
- Privacy settings: an app lock with Face ID, Touch ID or the passcode; hiding the app in the app switcher; tracking tags (utm_, fbclid…) taken off links you open or post; pictures from other sites only after a tap; clearing kept pictures and videos. Uploaded photos lose their location and camera details
- Account deletion (App Store requirement)
- In English and Turkish: the app follows the phone's language, or the one picked in Settings → OpenLemmy → Language
- Home / Inbox / You tabs; menu, search bar and "+" on top; a side menu with feeds and your communities
- Search for posts, comments, communities and people; a Media tab shows matching pictures and videos as a grid
- Save a post's picture or video to Photos (from the "…" menu or the full-screen viewer); the app only asks to add, never to read your photos
- Profiles: banner, picture, name, bio, post and comment counts, account age, moderated communities; Posts / Comments / About tabs. Tap any author to open theirs
- Your own profile on the You tab, which shows your picture: account switcher, edit name, bio, picture and banner, saved posts and comments, account settings
- Hold the You tab to see your accounts; slide up to one and let go to switch to it

## Building

Requirements: Xcode 26 or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
scripts/tor/build-tor.sh       # once after cloning: builds Tor from signed sources (see docs/TOR.md)
scripts/tor/build-bridges.sh   # once after cloning: obfs4 and Snowflake from the Tor Project's signed lyrebird (needs Go)
xcodegen generate
open OpenLemmy.xcodeproj
```

The generated project is committed too, so XcodeGen is only needed after changing `project.yml`.

The minimum iOS version is 18. Liquid Glass styling appears automatically on iOS 26 and later.

### Tests

The networking and model layer lives in the `OpenLemmyKit` Swift package and is tested with Swift Testing on macOS. Anything that needs a Lemmy server is tried on the local one in [scripts/testserver](scripts/testserver/README.md), never on other people's instances:

```sh
cd OpenLemmyKit
swift test                       # offline tests against recorded fixtures
OPENLEMMY_TOR_LIVE=1 swift test --filter "Tor live"   # starts the real Tor client and checks it
OPENLEMMY_TOR_BRIDGES_LIVE=1 swift test --filter "Tor bridges live"   # Tor through Snowflake, then obfs4
OPENLEMMY_REDGIFS_LIVE=1 swift test --filter "RedGifs"  # asks RedGifs' API for a video (add OPENLEMMY_TOR_LIVE=1 where it is blocked)
```

### Translations

Every translation is in one String Catalog, `OpenLemmy/Localizable.xcstrings` (English is the
source; Turkish is the only other language so far). Xcode adds new strings from the app's
code there when you build in Xcode. Strings from `OpenLemmyKit` use `String(localized:)`, which
looks them up in the app's bundle, so they live in the same catalog, marked as added by hand
(`extractionState: manual`); add new kit strings there yourself. To list every string, for
example to find untranslated ones:

```sh
xcodebuild -exportLocalizations -project OpenLemmy.xcodeproj -localizationPath build/loc -exportLanguage tr
```

To see the app in Turkish in the simulator without changing the simulator's language, launch it
with `-AppleLanguages "(tr)"`.

## Layout

```
OpenLemmy/                 SwiftUI app
  App/                     app entry, AppModel (accounts, active client)
  Features/Onboarding/     welcome, instance picker, sign-in
  Features/Feed/           feed and post cards
  Features/Post/           post view and comment tree
  Features/Account/        account switcher, deletion, about
OpenLemmyKit/              Swift package, no UI
  Networking/              HTTP client, errors, network configuration (the single place the Tor proxy is set)
  ../Sources/OpenLemmyTor/ starts the built-in Tor client and talks to it
  Models/                  version-independent models and queries
  API/V3, API/V4           one adapter per Lemmy API version
  Accounts/                account list, Keychain token store
  Instances/               suggested instances
```

The UI only sees the `LemmyClient` protocol. Each API version has its own wire types that map into the shared models, so supporting another server (for example PieFed) means adding one more adapter.

## Security and privacy

- Login tokens live in the Keychain (this device only, never synced) and are only sent to the instance they belong to; redirects to another host or to plain HTTP are refused.
- Links in posts and comments open only if they are web or email links, so content cannot trigger calls, other apps' deep links or local files.
- No analytics, no tracking, no server of ours behind the app. The privacy manifest declares no collected data.
- Photos are redrawn before upload, so GPS position, camera model and other metadata never leave the device. Large photos are scaled to 2560 px.
- Uploads only go to the account's own instance. An image you remove, or leave behind by closing the composer, is deleted from the instance again.
- Images in posts are loaded from wherever the post points, which shows your IP address to that host, unless Tor is on.
- Web links open in a Safari view inside the app, with its own cookies and history apart from Safari's (can be turned off). With Tor on they don't: the app asks first, since neither the Safari view nor the browser uses Tor.
- Instances' onion addresses work with Tor on (plain HTTP is allowed only to `.onion`, which Tor encrypts itself); without Tor they are refused before anything goes out.
- With Tor on, every request (API, pictures, videos) goes through Tor, or fails while Tor isn't connected; it never falls back to a direct connection. Tor resolves host names, so the phone's DNS sees nothing. Sign-in through another service (a web page) is turned off, and links that leave the app ask first. How Tor is built and kept up to date: [docs/TOR.md](docs/TOR.md).

## Website

[openlemmy.com](https://openlemmy.com) lives in [openlemmy-website](https://github.com/OpenLemmyApp/openlemmy-website). Its privacy, terms and licence pages are made from the files in this repository.

## Roadmap

1. Community page: banner, icon and description, with Liquid Glass buttons over the banner (back; search in the community, post, share, and a menu for block, contact moderators, about)
2. Inbox and notifications
3. ✅ Swipe gestures on posts and comments; app settings (theme, start feed, default sorts); drafts of posts and replies
4. ✅ Optional privacy mode: connect through an embedded Tor client

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).

The Lemmy logo is by Andy Cuccaro and licensed CC BY-SA 4.0.
