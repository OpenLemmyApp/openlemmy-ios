# Tor in OpenLemmy: how it is built and how to keep it healthy

Tor runs **inside the app**. It is compiled on our own machine from the source releases of
the Tor Project, OpenSSL and libevent, after checking their signatures. No prebuilt binary
from anyone else goes into the app. This file explains the setup and, above all, what has to
be looked after over time.

## What is where

| Piece | Where | In git? |
| --- | --- | --- |
| Build script (versions, SHA-256s, signer fingerprints are pinned in it) | `scripts/tor/build-tor.sh` | yes |
| Public keys of the allowed signers | `scripts/tor/keys/*.asc` | yes |
| Built library (tor + OpenSSL + libevent, one static lib per platform) | `OpenLemmyKit/Vendor/CTor.xcframework` | **no** (rebuilt by the script) |
| What went into the last build | `OpenLemmyKit/Vendor/CTor-versions.txt` | no |
| Swift side: starts Tor, talks to its control port | `OpenLemmyKit/Sources/OpenLemmyTor/TorService.swift` | yes |
| App side: the switch, waiting screen, settings, link prompts | `OpenLemmy/App/TorModel.swift`, `OpenLemmy/Features/Privacy/TorViews.swift` | yes |
| Licence texts shipped in the app (BSD/Apache require it) | `OpenLemmy/Resources/Licenses/` | yes |

**After cloning, run `scripts/tor/build-tor.sh` once** (about 5 minutes on an M-series Mac).
Without it the package does not resolve, because `Vendor/` is not in git.

Slices built: iPhone (arm64), simulator (arm64, Apple Silicon Macs only), macOS (arm64, so
`swift test` can build and run the kit).

## Why it is built this way

- **No prebuilt binaries.** Builds of Tor for iOS are not reproducible, so a binary from
  someone else cannot be checked against its source. We build from the signed source instead.
- **Every download is checked twice** before anything is compiled: the SHA-256 pinned in the
  script, and a signature from a key whose fingerprint is pinned in the script. A mismatch
  stops the script.
- **Plain upstream source, no patches.** Nothing of ours to re-apply on each update.
- **Small attack surface:** client only (`--disable-module-relay`, `--disable-module-dirauth`),
  no lzma/zstd (system zlib only), OpenSSL without apps, legacy ciphers, engines, QUIC, old
  TLS versions.
- **OpenSSL 3.5 is a long-term-support line** (security fixes until 2030-04-08), so it only
  needs patch updates, not migrations.

## Updating (the routine part)

### When

- **At once** when the Tor Project or OpenSSL publishes a security advisory that affects
  clients. Sources to follow:
  - Tor: the `tor-announce` mailing list and https://blog.torproject.org (tag "releases").
  - OpenSSL: the `openssl-announce` list and https://openssl-library.org/news/vulnerabilities/
  - libevent: rarely released; https://github.com/libevent/libevent/releases
- **Otherwise about once a month**, and in any case before every App Store release.
- **Watch Tor's support window:** https://gitlab.torproject.org/tpo/core/team/-/wikis/NetworkTeam/CoreTorReleases
  shows until when each series (0.4.9 today) gets fixes. The directory authorities publish
  "recommended versions"; a client that falls too far behind warns, and very old ones stop
  being able to connect. An app that is not updated for a long time will eventually break
  for its users, so do not let a release series run out.

### How (about 15 minutes)

1. Pick the new version on the official page (dist.torproject.org, openssl-library.org,
   libevent's GitHub releases).
2. In `build-tor.sh` change the version. Download the archive and its signature, check the
   signature by hand **with the keys in `scripts/tor/keys/`**, then put the new SHA-256 in
   the script. (For tor, the signed file is `tor-X.tar.gz.sha256sum`; its value must equal
   the pinned one, the script checks that too.)
3. Run `scripts/tor/build-tor.sh`. It must print "signature OK" and "SHA-256 OK" for all three.
4. If tor's `src/feature/api/tor_api.h` changed, read the diff: `TorService` depends on it.
5. Refresh the licence texts: copy `LICENSE` (tor), `LICENSE.txt` (OpenSSL) and `LICENSE`
   (libevent) from `build/tor/ios-arm64/<source folder>/` into `OpenLemmy/Resources/Licenses/`.
6. Tests:
   - `cd OpenLemmyKit && swift test` (the normal suite, includes `NetworkPathTests`),
   - `OPENLEMMY_TOR_LIVE=1 swift test --filter "Tor live"`: really starts Tor, checks
     check.torproject.org says `IsTor: true`, that an IP-only request is refused (no DNS leak),
     that an instance and a picture load, and that "network off" means requests fail.
7. On the phone: switch Tor on, Settings → Tor → "Check connection", scroll a feed, open a
   post with pictures, switch Tor off and on again.
8. Commit the script change (and licence files) with the versions in the message.

## Signing keys (careful here)

Allowed signers are pinned by fingerprint in `build-tor.sh` and their public keys are in
`scripts/tor/keys/`:

- tor: Nick Mathewson `2133 BC60 0AB1 33E1 D826 D173 FE43 009C 4607 B1FB`,
  David Goulet `B744 17ED DF22 AC9F 9E90 F491 42E8 6A2A 11F4 8D36`,
  Alexander Færøy `1C1B C007 A9F6 07AA 8152 C040 BEA7 B180 B149 1921`
  (signing subkey `5141 0245 4D0A 87DB 0767 A1EB BE6A 0531 C18A 9179`, the one listed on
  https://support.torproject.org/little-t-tor/verify-little-t-tor/)
- libevent: signed by Nick Mathewson's key above (he maintains libevent too)
- OpenSSL: `B146 647E 45A7 B339 47AB 226B 2A2C 87D1 6169 2D40` (https://openssl-library.org/source/)

If the script stops with "signed by an unexpected key", **do not just add the new key.** A
project may add or rotate signers, but that has to be confirmed on the project's own official
page (and ideally a second official place, such as the project's GitLab/GitHub or mailing
list announcement) before the key and its fingerprint go into the repository. An unexplained
new key is exactly what a compromised download would look like.

Keys also expire. If gpg reports an expired key, fetch the refreshed key (same fingerprint)
from keys.openpgp.org, check the fingerprint, and replace the file in `scripts/tor/keys/`.

## Other things that will need attention

- **New Xcode / iOS SDK.** A new Xcode can break the C build (new warnings as errors, SDK
  functions that configure picks up). The `ac_cv_func_*=no` overrides in the script exist
  for functions that are in the SDK headers but not usable in iOS apps; a new SDK may add
  more. The lowest OS versions are set in three places: the script (`IOS_MIN`, `MACOS_MIN`),
  `project.yml` and `OpenLemmyKit/Package.swift`; keep them equal.
- **Arti (Tor in Rust) will replace C tor.** The Tor Project is moving clients to Arti. When
  C tor stops being supported for clients, or Arti gets a stable way to embed it on iOS,
  `TorService` has to move to Arti. That is the biggest long-term item; follow
  https://gitlab.torproject.org/tpo/core/arti and the Tor blog. The app only depends on
  "start Tor, wait until ready, give me a SOCKS port, network on/off, new identity", so
  only `TorService.swift` and the build script should need to change.
- **App size.** Tor + OpenSSL + libevent add about 8.6 MB to the app binary (measured 2026-12-19: 28.3 → 36.9 MB). Keep an eye on it
  when updating.
- **App Store export compliance.** `ITSAppUsesNonExemptEncryption` is still `NO` in
  `project.yml`. With Tor inside, the app ships its own encryption beyond HTTPS. Before the
  first App Store upload this has to be answered properly (most likely "yes", under the
  mass-market exemption, with Apple's yearly self-classification report). Apple does allow
  Tor apps (Onion Browser is on the App Store).

## Behaviour to know about (not bugs to fix)

- **Tor can be started only once per app process** (`tor_api.h`). So "off" does not stop
  Tor; it sets `DisableNetwork 1`, which closes all of its connections. "On" again sets it
  back to 0 and waits until a circuit exists.
- When the network is switched off while a circuit is closing, Tor logs a warning starting
  with `Bug: Tried to open a socket with DisableNetwork set`. It is Tor's internal
  consistency check, not a crash and not a leak (the socket is refused).
- iOS pauses the app in the background, and Tor with it. On return Tor picks up again;
  the first requests may be slow.
- Debug builds log Tor at "notice" to the console, release builds only errors.

## Rules that keep Tor mode honest (do not relax them)

- `NetworkPathTests` fails if any code makes a `URLSession` outside `NetworkConfiguration`,
  uses `URLSession.shared` / `AsyncImage` / `AVPlayer(url:)`, adds a web view, or opens
  links with `UIApplication.shared.open` outside the places that ask first.
- While Tor is on but not ready, the network is `.blocked`: every request fails before a
  connection is made. Sessions use `proxyConfigurations` with `allowFailover = false`, so a
  missing proxy is an error, never a direct connection.
- `SafeSocks 1`: Tor refuses requests that carry an IP number instead of a host name, so a
  name resolved by the phone (a DNS leak) cannot go out.
- `IsolateDestAddr`: each destination host gets its own circuit, so an image host and the
  instance do not see the same exit.
- OAuth sign-in is not offered while Tor is on: it is a web view, and WebKit has been shown
  to leak the real address past an app's proxy (mysk, August 2026).
- Links that leave the app (Safari, Mail) ask first while Tor is on, and offer to copy
  instead.

## Onion services

- `OnionAddress` (kit) decides: version 3 onion names (56 base32 characters before
  `.onion`) get `http://`, everything else `https://`. Plain HTTP is fine there because Tor
  encrypts and authenticates the connection to the address itself.
- `OpenLemmy/Info.plist` holds the one App Transport Security exception: `onion` with
  subdomains, insecure HTTP allowed. Nothing else may use plain HTTP.
- Sessions without a SOCKS proxy get `OnionGuardURLProtocol`, which fails any `.onion`
  request at once, so the name never reaches the phone's DNS (a kit test checks this).
- Redirects and uploads must keep the same scheme and host; plain HTTP is accepted only for
  onion hosts (`RedirectGuard`, `HTTPClient`).
- Checked 2026-12-20 with lemmy.blahaj.zone's onion address: in the live kit test and in the
  simulator (site info, icon and banner over Tor).

## Instances that block Tor

`HTTPClient.isBrowserCheck` turns a Cloudflare or DDoS-Guard challenge (a `cf-mitigated`
header, a 403/429 from such a server, or a challenge page) into
`LemmyError.browserCheck`, which suggests New identity or using that instance without Tor.
An ordinary error page, such as a 503 while an instance is down, stays a plain HTTP error.

## Not done yet

- Bridges / pluggable transports (obfs4, Snowflake) for places where Tor itself is blocked.
  They are separate programs that would also have to be built and verified like Tor.
- GeoIP files (only needed to choose exit countries; not used).
