# Networking and privacy

The rule behind this page: **every request the app makes goes through one place**, which
knows the network setting (direct, blocked, or Tor). A request that would bypass it is a bug,
and a test looks for such requests (`NetworkPathTests`, see [[Testing]]).

## `NetworkConfiguration` and the sessions

`Networking/HTTPClient.swift`:

| Setting | Meaning |
| --- | --- |
| `.direct` | Normal connections |
| `.blocked` | Tor is switched on but not connected yet: every request fails at once |
| `.tor(socksPort:)` | Every request goes through Tor's SOCKS5 port on 127.0.0.1 |

Three kinds of session are made from it:

- **`makeSession`** is for instance APIs. It has no URL cache and keeps no cookies
  (`httpCookieAcceptPolicy = .never`, `httpShouldSetCookies = false`, no cookie storage).
  Lemmy logs in with a token, not a cookie. A Cloudflare cookie set on one account's requests
  would otherwise ride along on another account's requests to the same host, and tie the
  accounts together.
- **`makeThirdPartySession`** is for Open-Meteo, RedGifs and GitHub: ephemeral, with no cookies.
- **`makeImageSession`** is for pictures and videos. It has a disk cache, so pictures don't
  download twice, and no cookies.

`applyProxy` sets the SOCKS proxy with **no failover**. If Tor is not there, the request
fails; it never goes out directly. Without Tor, `OnionGuardURLProtocol` refuses `.onion`
addresses before anything is sent, because looking them up would leak them to the DNS server.

## Guards

- **`RedirectGuard`** is for requests that carry a login token. A redirect may only stay on
  the same host and scheme. A redirect to another host, or from https to http, is refused, so
  the token can never be sent somewhere else.
- **`LocalAddress` and `MediaRedirectGuard`** are for pictures and videos, whose addresses come
  from posts, so from strangers. Loading is refused, also after a redirect, when the address is:
  - `localhost` or a `.local` name;
  - a private, loopback, link-local, CGNAT or multicast IPv4 address, including short forms
    such as `127.1` that `inet_aton` accepts;
  - IPv6 `::1`, `fc00::/7`, `fe80::/10`, multicast, or an IPv4-mapped address.

  Without this, a post could make every reader's phone send requests to their own router or
  printer. `*.localhost` stays allowed for the local test server. What is not caught:
  **DNS rebinding**, meaning a public name that resolves to a private address. The phone's
  resolver gives the app no way to check this before connecting.
- **`SafeLinks`** is for links in posts and comments. Only `http`, `https` and `mailto` open, so
  content cannot start calls, open other apps' deep links or read local files. Links to Lemmy
  pages (`/c/name@host`, `/u/name`, post and comment URLs) open inside the app
  (`LemmyLink.parse` → `LemmyLinkView`). Other instances' pages are looked up through the
  account's own instance, so the user can vote and reply with their account.
- **`TrackingParameters`**: `utm_*`, `fbclid` and similar are removed from links that are
  opened or posted (Settings → Privacy → "Clean links", on by default).

## Pictures: `ImagePipeline` and `RemoteImage`

`RemoteImage` (`Components/RemoteImage.swift`) takes the place of `AsyncImage` everywhere.
`AsyncImage` would use `URLSession.shared`, which goes around Tor.

- Pictures are downloaded with the image session, checked with `LocalAddress`, and decoded at
  the size shown (`maxSize`). They are kept in memory between screens, so lists don't flash.
- Animated GIFs and WebP play when `animated` is set, unless Reduce Motion is on. Only frames
  on screen are redrawn.
- **"Pictures from other sites" off** (Settings → Privacy): pictures not hosted on the
  account's instance wait for a tap. Avatars and icons just keep their placeholder. Every
  picture shows the reader's IP address to its host unless Tor is on, and this setting is
  the way to avoid that without Tor.

## Videos: `VideoStore` and `InlineVideoView`

- **The player only ever gets a local file.** `AVPlayer` makes its own requests, around the
  app's network setting and around Tor. So `VideoStore` downloads the file through the image
  session, then hands the player the file on disk. Nothing loads until the play button is
  tapped. Videos start muted and never stop music that is already playing.
- The same `LocalAddress` check applies, and `DownloadWatcher` refuses redirects to local
  addresses.
- `.gifv` links (Imgur) become `.mp4`.
- **RedGifs** (`Networking/RedGifs.swift`) hands out files only through its API: first a
  short-lived guest token, then the video's address. This contacts RedGifs on the user's
  behalf, so it is **off by default** and offered only to accounts that show NSFW
  (Settings → Content).
- `MediaSaver` saves a picture or video to Photos. It asks for *add only* access, never read
  access. WebP and AVIF are saved as JPEG.

## Links that leave the app

`Features/Privacy/ExternalLinks.swift`:

- Web links open in an `SFSafariViewController` inside the app, which has its own cookies and
  history apart from Safari's. This can be turned off.
- **With Tor on, the app asks first** and offers only the browser, because neither the Safari
  view nor the browser uses the app's Tor.
- The app's own pages, such as its GitHub, always open in the browser.

## Other services the app talks to

| Service | When | Why |
| --- | --- | --- |
| The account's instance | Always | It is a Lemmy client |
| Hosts of pictures and videos in posts | When shown (see the setting above) | Content |
| `raw.githubusercontent.com` | Opening Privacy policy, Terms or Acknowledgements | So these can change without an app update (`ProjectDocuments`) |
| Open-Meteo | Only after a town is picked in My Town | Weather and town search, no key, no account |
| RedGifs | Only with the RedGifs switch on | To play RedGifs links |
| check.torproject.org | Only on "Check connection" in Tor settings | To prove the app is really on Tor |

All of them go through the same network setting. There is no analytics, no crash reporter and
no push service. The privacy manifest declares no collected data, and
the reasons for the system calls Apple asks about: UserDefaults, file sizes and dates, and the
system clock (the last two mostly for Tor). When Tor or a bridge is updated, check the built
app's symbols (`nm -u`) for new ones, such as `statfs`.

## Privacy switches on the phone

`Features/Privacy/PrivacyShield.swift`, Settings → Privacy:

- **App lock**: Face ID, Touch ID, Optic ID or the passcode when the app opens and when it comes
  back. Only someone who can unlock the phone can turn it on. The lock and the app-switcher
  cover live in a **window of their own above everything**, sheets included. Until the first
  unlock, nothing of the app is drawn.
- **Hide in app switcher**: covers the app while it is in the background. The cover shows
  the lemming of the icon the user picked.
- **Always erase** when deleting (see [[Writing]]).
- **Clear kept pictures and videos** (`DeviceCaches`).

## What is still open

These were found in the security scan and left as they are on purpose, or for later:

- Accounts on the same instance share a Tor circuit (`IsolateDestAddr` isolates by
  destination, not by account).
- Tor's SOCKS port on 127.0.0.1 has no password. Other apps on iOS cannot reach it, but a
  simulator on a Mac shares the Mac's network.
- DNS rebinding is not caught (see above).
- A copied message goes to the Universal Clipboard like any other copy.
