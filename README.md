# OpenLemmy

A native iOS client for [Lemmy](https://join-lemmy.org), the federated link aggregator. It aims to feel familiar to people coming from Reddit while keeping Lemmy's federated model front and centre.

> OpenLemmy is an independent project and is not made by the Lemmy developers.

## Status

Early development (v0.1). Working today:

- Works with both **Lemmy 0.19 (API v3)** and **Lemmy 1.0+ (API v4)**; the version is detected per instance
- Instance suggestions with live sign-up mode and activity, guest browsing, sign-in with two-factor codes
- Multiple accounts, tokens kept in the Keychain
- Feed with Subscribed / Local / All, every sort including Top windows, cursor paging
- Card-style posts, image previews, link cards, NSFW blur, voting and saving
- Post view with a collapsible comment tree
- Account deletion (App Store requirement)

## Building

Requirements: Xcode 26 or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
xcodegen generate
open OpenLemmy.xcodeproj
```

The generated project is committed too, so XcodeGen is only needed after changing `project.yml`.

The minimum iOS version is 18. Liquid Glass styling appears automatically on iOS 26 and later.

### Tests

The networking and model layer lives in the `OpenLemmyKit` Swift package and is tested with Swift Testing on macOS:

```sh
cd OpenLemmyKit
swift test                       # offline tests against recorded fixtures
OPENLEMMY_LIVE=1 swift test      # also hits lemmy.world (v3) and voyager.lemmy.ml (v4), read-only
```

## Layout

```
OpenLemmy/                 SwiftUI app
  App/                     app entry, AppModel (accounts, active client)
  Features/Onboarding/     welcome, instance picker, sign-in
  Features/Feed/           feed and post cards
  Features/Post/           post view and comment tree
  Features/Account/        account switcher, deletion, about
OpenLemmyKit/              Swift package, no UI
  Networking/              HTTP client, errors, network configuration (single place for a future Tor proxy)
  Models/                  version-independent models and queries
  API/V3, API/V4           one adapter per Lemmy API version
  Accounts/                account list, Keychain token store
  Instances/               suggested instances
```

The UI only sees the `LemmyClient` protocol. Each API version has its own wire types that map into the shared models, so supporting another server (for example PieFed) means adding one more adapter.

## Roadmap

1. Comment and post composer, image upload
2. Communities, profiles, search, inbox and notifications
3. Reporting and blocking in the UI, in-app sign-up
4. Reddit-style swipe gestures, themes, settings
5. Optional privacy mode: connect through an embedded Tor client

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).

The Lemmy logo is by Andy Cuccaro and licensed CC BY-SA 4.0.
