# Decisions

The reasons behind choices that keep coming up. Before changing one of these, read why it was
made.

## Product

- **Native SwiftUI, Reddit-familiar but not a Reddit clone.** The aim is for people leaving
  Reddit to feel at home. That means a bottom tab bar, a search bar on top, "+" to post, a side
  menu, swipe actions and the vote pill. It uses Liquid Glass on iOS 26.
- **Every Lemmy API feature, moderator and admin tools included.** A client that cannot do a
  moderator's job loses the people who keep communities alive.
- **Both API versions.** Most instances ran 0.19 when this started, and 1.0 is where Lemmy is
  going.
- **GPL-3.0-or-later.** Forks must stay open. The artwork is CC BY-SA 4.0 because it comes from
  the Lemmy logo.
- **App Store safety is not optional.** Reporting, blocking, NSFW controls and account deletion
  were built early.
- **Other platforms** (Android, desktop, web) would be separate code bases later. PieFed support
  is possible through another adapter, but was put off because PieFed has few users.

## Privacy

- **No servers of our own, no analytics, no crash reporting, no third-party SDKs.** Nothing to
  breach, subpoena or sell.
- **No push notifications.** Push needs a server that holds tokens and sees who hears from whom.
  The app checks every 60 seconds while it is open instead.
- **Tor built in, not through Orbot.** A feature that needs a second app is one most people
  never turn on. It is offered on the first screen, before any request, and it fails closed:
  nothing goes out until Tor is ready, and never directly. See [[Tor]].
- **Tor is built from signed source, never from someone else's binary.** iOS Tor builds are
  not reproducible, so a binary could not be checked.
- **One way out for every request**, enforced by a test that reads the source. Otherwise Tor
  would silently miss pictures, videos or web views. See [[Testing]].
- **OAuth is off with Tor on.** WebKit has been shown to leak the real address past a proxy.
- **The video player only gets local files.** `AVPlayer` would make its own requests around
  Tor.
- **Photos are redrawn and videos are re-wrapped before upload**, so location and device data
  never reach a public, federated server.
- **Media can't reach the home network** (`LocalAddress`). Post content comes from strangers.
- **No cookies on API requests.** A Cloudflare cookie would link two accounts on the same
  instance.
- **RedGifs off by default.** Playing it contacts RedGifs on the user's behalf.
- **The privacy texts are read from GitHub**, so they can be corrected without an app update
  and the app cannot carry an outdated policy.
- **Random usernames at sign-up** are advice, not enforcement. The same name on several
  instances links accounts, and only the user can choose not to do that.

## Honesty in the interface

- **Say what is local.** Pins, folders, hidden and locked chats, NSFW finer choices, drafts and
  the lemming exist on this phone only, and the screens say so. Hidden chats are not hidden on
  the website or from admins, and the text says exactly that.
- **Say what Lemmy can't do.** It has no group chats, no end-to-end encryption, no reliable read
  receipts, and no way to end one login. Delete only hides, and erase is the closest a user can
  get.
- **Say what a change costs.** Every delete, purge, ban and hand-over question names the
  consequence, and whether it can be undone.
- **Don't claim failure when the request may have arrived.** If the answer is lost, the app
  checks the state or says so.

## NSFW

- The adult audience is fully served, but someone who never joined an NSFW community should not
  meet NSFW on the front page. Pages opened on purpose (a community, a post) then show
  everything, blurred if chosen.
- NSFW is turned on at the instance's website only, never in the app, and guests see none:
  App Review Guideline 1.2 asks for it. The design history is in
  [docs/ROADMAP.md](https://github.com/OpenLemmyApp/openlemmy-ios/blob/main/docs/ROADMAP.md).

## Messages

- **A tab of their own**, with an inbox only for notifications. The owner finds Reddit's mixed
  inbox bad.
- **An encrypted local copy, on by default**, so search works and chats open instantly. It is
  excluded from backups, because a key that never leaves the phone cannot decrypt a restored
  file anyway.
- **The secret word is a search term**, not a separate screen, so hidden chats leave no visible
  entry point.

## Code

- **Everything testable goes into the kit.** The app target has no unit tests.
- **One `HomeRoute` enum for every page**, so any tab can open anything, and links from content
  open in the current stack.
- **Rows don't present sheets**; lists do (`rowSheets()`). This avoids SwiftUI styling bugs.
- **Debug hooks are only in `#if DEBUG`.** Release builds have no hidden switches.
- **Workarounds name the bug they work around**, so they can be removed later (see
  [[Maintenance]] → Xcode and iOS).

## Testing

- **No tests on real instances.** Automated test actions look like spam to an instance and
  cost its admins time, so features are tested on the local test servers only.
- **OAuth was never tried with a real provider**, at the owner's request. It was tested against
  a fake OIDC server on the local test instance.
