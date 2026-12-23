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
| Bridge transports: build script (tag, commit, signer fingerprints pinned in it) | `scripts/tor/build-bridges.sh` | yes |
| Our glue that runs obfs4 and Snowflake inside the app (Go, ~100 lines) | `scripts/tor/pt/openlemmy_pt.go` | yes |
| Built bridge library (lyrebird + Go runtime) | `OpenLemmyKit/Vendor/CPT.xcframework`, `CPT-versions.txt` | **no** |
| The built-in bridge lines | `OpenLemmyKit/Sources/OpenLemmyTor/BuiltInBridges.swift` | yes |
| Bridge settings and the pasted-line checker | `OpenLemmyKit/Sources/OpenLemmyTor/TorBridges.swift`, `OpenLemmy/Features/Privacy/TorBridgesView.swift` | yes |

**After cloning, run `scripts/tor/build-tor.sh` and `scripts/tor/build-bridges.sh` once**
(about 5 minutes and 2 minutes on an M-series Mac; the second needs Go). Without them the
package does not resolve, because `Vendor/` is not in git.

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
- **App Store export compliance.** `ITSAppUsesNonExemptEncryption` is left out
  of `project.yml`, so App Store Connect asks about encryption for each build. `YES` was refused
  at upload on 2026-12-23 ("Invalid Export Compliance Code"): it needs a code that Apple gives
  only after approving documents. `NO` would skip the question, though Tor and OpenSSL are
  standard algorithms that are not the ones inside iOS. In App Store Connect answer "standard encryption algorithms instead of, or in addition to, Apple's".
  Apple asks for a French encryption declaration if the app is sold on the App Store in France;
  until there is one, leave France out of the countries. US rules (15 CFR 742.15(b)) leave out
  publicly available source code with standard cryptography, with no notification, so a yearly
  report is probably not needed. That text speaks of source code; that the built app is covered
  too has not been confirmed. Checked 2026-12-23; not legal advice. Apple does allow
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

## Bridges (obfs4 and Snowflake)

For places where Tor itself is blocked. Settings → Tor → Bridges (also on the "Connecting
through Tor" screen): None, Snowflake, obfs4 (built in), or bridge lines the user pastes.

**How it works.** Both transports come from the Tor Project's **lyrebird** (Tor Browser runs
Snowflake from lyrebird too). Tor normally starts lyrebird as a separate program, which iOS
does not allow, so `openlemmy_pt.go` runs lyrebird's obfs4 and Snowflake client code inside
the app, each behind a SOCKS5 listener on 127.0.0.1, and Tor gets
`ClientTransportPlugin obfs4 socks5 127.0.0.1:<port>`. The glue is lyrebird's own
`clientHandler` minus process plumbing; it adds no module of its own and is built inside the
lyrebird checkout, so it uses exactly lyrebird's signed `go.sum`.

- With bridges chosen, Tor is **started** with them (`--UseBridges 1 --Bridge …`), so it
  never contacts the Tor network directly first. Changing bridges while Tor runs: network
  off (closes every connection), `SETCONF`, network on; the app shows the waiting screen in
  between and sends nothing.
- Pasted lines are checked (`TorBridges.normalized`): only obfs4 and Snowflake, an IPv4 or
  [IPv6] address, a 40-hex fingerprint, `key=value` arguments, obfs4 needs `cert=`, and no
  quotes, backslashes or control characters (they would change the control command).
- Size: the phone app grows by about 18 MB (Release, before App Store compression; the app
  binary went from 38 MB to 56 MB). Most of it is Snowflake's WebRTC stack and the Go runtime.
- The Go runtime starts when the app loads (that is how a Go library works); the listeners
  only start when bridges are first used.

**Who sees what** (also said in the app):
- obfs4: the bridge sees the user's IP address and that they use Tor, not what they do.
  The built-in bridges are public, so some countries block them; private ones come from
  bridges.torproject.org (picture test), email (bridges@torproject.org, from Gmail or Riseup)
  or Telegram (@GetBridgesBot).
- Snowflake: the volunteer proxy sees the IP address. To find a proxy, the client first
  asks Snowflake's broker through a CDN (domain fronting; today CDN77 with datapacket.com
  fronts, from the built-in line). STUN servers listed in the line see the IP too (WebRTC).
- Snowflake brings far more third-party code than obfs4 (WebRTC from pion, an AWS SDK for its
  SQS rendezvous, kcp, smux…): 61 Go modules in all. They are the ones Tor Browser ships.

**Checked** (2026-12-20): `OPENLEMMY_TOR_BRIDGES_LIVE=1 swift test --filter "Tor bridges live"`
starts Tor with Snowflake, then switches to obfs4, then back to none, and each time checks
that every built circuit's first hop is one of the chosen bridges and that check.torproject.org
sees Tor. In the simulator: Snowflake (about 50 s to connect), obfs4, a pasted obfs4 line, and
back to none. Not tried yet on the phone or on a network that really blocks Tor.

### Updating the bridge transports

Same rhythm as Tor (monthly, before releases, at once on a security fix), following
Tor Browser:

1. In tor-browser-build (`main`), `projects/lyrebird/config` gives the version Tor Browser
   ships (`version:`); its tags are signed (`tag_gpg_id: 1`) with `keyring/anti-censorship.gpg`.
2. Clone lyrebird, `git verify-tag <version>` with that keyring, note the commit
   (`git rev-parse <version>^{commit}`).
3. In `build-bridges.sh` set `LYREBIRD_TAG` and `LYREBIRD_COMMIT`. Run it. It stops on a wrong
   commit, a signature from a key not in `SIGNERS`, or any module that doesn't match go.sum.
4. If lyrebird's `clientHandler` (cmd/lyrebird/lyrebird.go) changed, bring the same change to
   `openlemmy_pt.go`. If the module list changed, look at what is new.
5. Commit `bridges.txt` (licences, rewritten by the script), run the bridge live test, build
   the phone app.

Keys: `scripts/tor/keys/anti-censorship.asc` holds Cecylia Bocovich (cohosh,
5A61 8CE8 4088 3942 BAF1 334F 009D E379 FD9B 7B90) and Shelikhoo
(40BB CBED 223F 5EB2 A03E F657 D7D7 A110 ABC7 9A6C), the current, unexpired keys in Tor
Browser's anti-censorship keyring. If a release is signed by someone new, check the key
against that keyring and the Tor Project's GitLab before adding it to `SIGNERS`.

### Updating the built-in bridges

`BuiltInBridges.swift` is `conf/builtin.json` from
https://gitlab.torproject.org/tpo/anti-censorship/rdsys-admin at the commit tor-browser-build
pins in `projects/moat-settings/config`. When Tor Browser moves that pin (bridges are retired
and replaced from time to time), copy the new obfs4 and Snowflake lines over (leave meek
out) and update the commit in the file's comment. The "builtInBridgesAreUsable" test checks
every line still passes the checker.

## Not done yet

- webtunnel, meek and Conjure (lyrebird has the first two; not offered, to keep it simple).
- Asking the Tor Project for bridges from inside the app (Moat, which Tor Browser uses).
- GeoIP files (only needed to choose exit countries; not used).
