# OpenLemmy wiki

OpenLemmy is a native iOS client for [Lemmy](https://join-lemmy.org), written in SwiftUI and
licensed GPL-3.0-or-later. This wiki is the project's memory: what every part of the app does,
how it does it, and **why** it was built that way. When a decision looks odd, the reason is
usually written down here.

The README covers building and the feature list. This wiki goes one level deeper.

## The short version

- **Two layers.** The `OpenLemmy` app target holds the SwiftUI screens, about 25,000 lines. The
  `OpenLemmyKit` Swift package holds networking, models and storage, about 13,000 lines. It has
  no UI and is tested on macOS with Swift Testing.
- **Two Lemmy APIs.** API v3 is for Lemmy 0.19 and API v4 is for Lemmy 1.0. Screens only ever
  see the `LemmyClient` protocol. See [[API versions|API-Versions]].
- **Privacy first, honestly told.** The app has no analytics, no servers of its own and no
  third-party SDKs. Tor is built in. Anything that only lives on this phone says so in the
  app. See [[Networking and privacy|Networking-and-Privacy]] and [[Tor]].
- **Everything the API offers.** That includes moderator and admin tools, on both API
  versions. See [docs/API_COVERAGE.md](https://github.com/OpenLemmyApp/openlemmy-ios/blob/main/docs/API_COVERAGE.md).
- **Minimum iOS 18.** Liquid Glass appears on iOS 26 and later.

## Pages

**How it is built**
- [[Architecture]]: the app and kit layers, `AppModel`, navigation
- [[API versions|API-Versions]]: v3 and v4, the connector, the shared models
- [[Networking and privacy|Networking-and-Privacy]]: sessions, redirect guards, local
  addresses, the image and video pipeline
- [[Tor]]: the built-in Tor client and its bridges (the full maintenance guide is
  [docs/TOR.md](https://github.com/OpenLemmyApp/openlemmy-ios/blob/main/docs/TOR.md))
- [[Storage]]: what is kept on the phone, where, and how it is protected

**Features**
- [[Accounts and sign-in|Accounts-and-Sign-In]]: sign in, 2FA, OAuth, sign up, guests,
  signing out
- [[Feeds and posts|Feeds-and-Posts]]: feeds, post cards, the post page, media, NSFW
- [[Comments and Markdown|Comments-and-Markdown]]
- [[Writing]]: composers, drafts, uploads, metadata stripping, delete and erase
- [[Messages]]: the Messages tab, the encrypted archive, locks, hidden chats, folders
- [[Inbox and notifications|Inbox-and-Notifications]]
- [[Communities, search and discovery|Communities-Search-Discovery]]
- [[Profile and settings|Profile-and-Settings]]: You tab, settings pages, backup, app icons
- [[Moderation]]
- [[Administration]]
- [[News, My Town and My Lemming|News-Town-Lemming]]

**Working on the project**
- [[Testing]]: kit tests, the network path guard, the local test server, tests that use the network
- [[Building and releasing|Building-and-Releasing]]: XcodeGen, Tor build, design scripts,
  App Store
- [[Localization]]
- [[Decisions]]: the reasons behind choices that come up again and again
- [[Maintenance]]: everything that needs a look now and then, with how to do it

## Where else to look

| File | What is in it |
| --- | --- |
| `README.md` | Feature list, building, layout, security summary |
| `docs/TOR.md` | Tor: how it is built, how to update it, rules that must not be relaxed |
| `docs/ROADMAP.md` | Non-API work: what was planned, decided and built |
| `docs/API_COVERAGE.md` | Every Lemmy endpoint and whether the app uses it |
| `scripts/testserver/README.md` | The local Lemmy 0.19 and 1.0 test servers |
| `store/APP_STORE.md` | App Store texts, privacy label, notes for review |
| `PRIVACY.md`, `TERMS.md`, `ACKNOWLEDGEMENTS.md` | Read by the app from GitHub at run time |
| `design/ATTRIBUTION.md` | Where the icon and logos come from, and their licence |
