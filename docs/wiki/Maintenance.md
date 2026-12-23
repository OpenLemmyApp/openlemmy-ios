# Maintenance

Everything in the project that goes stale on its own, with when to look and how. Code that
depends on something listed here points back to this page.

## Calendar at a glance

| When | What |
| --- | --- |
| **At once** on a security advisory | Tor, OpenSSL, libevent, lyrebird |
| **About monthly**, and before every release | Tor and friends; bridge transports and built-in bridges (follow Tor Browser) |
| **Every few months** | News community lists; suggested instances; Lemmy releases and the API coverage list |
| **Before every App Store release** | Everything above, plus the [release checklist](Building-and-Releasing#release-checklist) |
| **When Xcode or iOS changes** | Tor build, deployment targets, Liquid Glass behaviour |
| **Before the first App Store upload** | Export compliance answer |

## Tor, OpenSSL, libevent

The full procedure, with signing keys and fingerprints, is **[docs/TOR.md](https://github.com/OpenLemmyApp/openlemmy-ios/blob/main/docs/TOR.md)**. In short:

1. Pick the new version on the official page.
2. Change the version in `scripts/tor/build-tor.sh`. Check the signature by hand with the keys
   in `scripts/tor/keys/`, then pin the new SHA-256.
3. Run the script. It must say "signature OK" and "SHA-256 OK" for all three.
4. If `tor_api.h` changed, read the diff: `TorService` depends on it.
5. Copy the three licence files into `OpenLemmy/Resources/Licenses/`.
6. Run `swift test`, then `OPENLEMMY_TOR_LIVE=1 swift test --filter "Tor live"`.
7. On a phone: Tor on, Check connection, scroll a feed, open pictures, Tor off and on.
8. Commit the script and licences with the versions in the message.

What to watch:

- **Never add a signing key** just because the script stopped. A new key must be confirmed on
  the project's official pages first. An unexplained new key is what a compromised download
  looks like.
- Keys expire. Refresh them from keys.openpgp.org (same fingerprint) and check the fingerprint.
- **Tor's support window.** A client that falls too far behind is warned, then stops
  connecting. Do not let a release series run out.
- **Arti.** When C tor stops being supported for clients, or Arti can be embedded on iOS,
  `TorService.swift` and the build script move to Arti. The app relies on very little: start,
  wait until ready, a SOCKS port, network on/off, new identity.
- **App size.** Tor adds about 8.6 MB. Keep an eye on it.

## Bridge transports and built-in bridges

Follow Tor Browser (tor-browser-build, `main`):

- **lyrebird**: the version in `projects/lyrebird/config`. Verify the signed tag with the
  anti-censorship keyring, then set `LYREBIRD_TAG` and `LYREBIRD_COMMIT` in
  `scripts/tor/build-bridges.sh`. If lyrebird's client handler changed, mirror the change in
  `scripts/tor/pt/openlemmy_pt.go`.
- **Built-in bridges**: `OpenLemmyKit/Sources/OpenLemmyTor/BuiltInBridges.swift` is
  `conf/builtin.json` from rdsys-admin at the commit Tor Browser pins in
  `projects/moat-settings/config`. Copy the obfs4 and Snowflake lines (not meek) and update the
  commit in the file's comment. The `builtInBridgesAreUsable` test checks every line.
- Then run `OPENLEMMY_TOR_BRIDGES_LIVE=1 swift test --filter "Tor bridges live"`.

## News community lists

`OpenLemmyKit/Sources/OpenLemmyKit/Models/NewsDesk.swift` (`NewsTopic.communities` and
`regionalCommunities(country:)`). The lists were picked on 2026-12-21. Every few months:

1. **List the biggest active communities**, as seen from a large instance such as lemmy.world.
   On the web: Communities → All, sort by "Top month" or "Active" (or call
   `GET /api/v3/community/list?type_=All&sort=TopMonth&limit=50`). Note the follower count and
   the newest post date.
2. **Check every community already in the lists.** It must exist, be open, and have posted in
   the last few days. Replace it if it closed, moved, went quiet, or became NSFW.
3. **Keep each topic to a handful** (3 to 5), the biggest first, preferably spread over
   several instances, so one instance going down doesn't empty a topic. Prefer communities
   about news, not memes.
4. **Regional lists**: one entry per ISO 3166 code. European countries without a list of
   their own fall back to Europe's. Only add a country if its community is active.
5. Update the date in the comment at the top of `NewsDesk.swift`.
6. Run `swift test --filter News`. `topicsAreAddresses` checks that every entry is a
   `name@host` address.
7. In the simulator, open each topic and look at the "couldn't reach" note under the feed. A
   community listed there from a big instance usually means it is gone.

A community that cannot be reached is skipped and named under the feed, so a stale list
degrades gracefully rather than breaking the page.

## Suggested instances

`OpenLemmyKit/Sources/OpenLemmyKit/Instances/InstanceDirectory.swift` is a hand-picked list
for people who have never heard of instances. Live numbers and sign-up mode come from each
instance when the picker opens, so the list only needs hosts. Every few months:

- Remove instances that are down, closed for good, or no longer moderated. A row that always
  fails in the picker is the hint.
- Keep a mix: general, technology, regional and interest. Mark languages with BCP 47 codes.
- Prefer instances with open sign-up, active admins and a clear code of conduct.
- Keep the blurbs short and neutral.

## Lemmy releases

- **A new 0.19.x** usually needs nothing. Try it on the local test server (see [[Testing]]).
- **1.0 final and later.** `docs/API_COVERAGE.md` was built against lemmy-js-client `main`
  in December 2026, and the test server runs `1.0.0-beta.3`. When 1.0 is released:
  - move `scripts/testserver/docker-compose.yml` to the release image;
  - re-check the endpoints that were "skipped until a release ships them";
  - re-check the server quirks noted in `scripts/testserver/README.md` (for example, the
    captcha 404 may be fixed);
  - update the fixtures if the JSON changed.
- **A future API v5** gets its own client and a new case in
  `LemmyConnector.apiVersion(forServerVersion:)`.

## Third-party services

| Service | Where | If it changes |
| --- | --- | --- |
| Open-Meteo | `Networking/OpenMeteo.swift` (geocoding and forecast URLs) | My Town and the lemming's weather fail quietly; `decodesWeather` covers the format |
| RedGifs | `Networking/RedGifs.swift` (`api.redgifs.com/v2`) | Their API has changed before. Run `OPENLEMMY_REDGIFS_LIVE=1 swift test --filter RedGifs` |
| GitHub raw files | `Networking/ProjectDocuments.swift` reads `PRIVACY.md`, `TERMS.md` and `ACKNOWLEDGEMENTS.md` from `raw.githubusercontent.com/OpenLemmyApp/openlemmy-ios/main/` | Moving or renaming the repository, the branch or these files breaks the About pages of released apps. Keep the old paths working |
| check.torproject.org | `LemmyConnector.checkTor` | Only the "Check connection" button depends on it |

## Xcode and iOS

- A new Xcode can break the Tor C build: new warnings become errors, or the SDK gains functions
  that configure picks up. Add `ac_cv_func_*=no` overrides as described in docs/TOR.md.
- Keep the minimum OS equal in `project.yml`, `OpenLemmyKit/Package.swift` and the Tor build
  script.
- Workarounds for iOS 26 bugs are marked in the code with what was seen. Re-check them on new
  iOS versions and remove them when the bug is gone:
  - `MarkdownEditor` has no `selection:` binding (it dropped letters);
  - the top bar avoids `.scrollEdgeEffectStyle(.hard)` (it swallowed taps);
  - a `PhotosPicker` inside a `Menu` never opens;
  - sheets are presented from lists, not rows.

## App Store

- **Export compliance.** `ITSAppUsesNonExemptEncryption` is left out, so answer the question in
  App Store Connect for each build: Tor and OpenSSL are standard encryption that is not part of iOS. Selling in France needs a French encryption declaration, so
  leave France out until there is one. The yearly US report is probably not needed for open source
  with standard cryptography; what was and wasn't confirmed is in
  [docs/TOR.md](https://github.com/OpenLemmyApp/openlemmy-ios/blob/main/docs/TOR.md).
- Screenshots in `store/screenshots` show made-up content. Retake them when the UI changes
  noticeably.
- Bundled licences in `OpenLemmy/Resources/Licenses` must follow every Tor, OpenSSL, libevent
  or lyrebird update (`bridges.txt` is rewritten by `build-bridges.sh`).

## Leak check before every commit

Test-server addresses, mock tokens and debug markers must never reach the sources. This must
print nothing:

```sh
grep -rn "8540\|mocktest\|OLDBG\|8542\|screenshot-token\|127.0.0.1:85" \
  OpenLemmy OpenLemmyKit/Sources project.yml scripts design/*.py
```

Also never commit `build/` (git-ignored). It holds the test server's `.env` with passwords.

## Repository habits

- Commits are GPG-signed, and the commit author email stays as it is.
- Commit messages explain *why*, in plain words. The code comments do the same. When a
  decision changes, update the comment and the matching wiki page together.
