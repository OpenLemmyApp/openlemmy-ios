# Testing

There are three layers: fast kit tests, opt-in live tests, and manual tests in the simulator
and on a phone against local test servers and, carefully, real accounts.

## Kit tests (Swift Testing, macOS)

```sh
cd OpenLemmyKit
swift test
```

There are about 300 tests in 60 suites, and they run in seconds. They cover:

- **Decoding** both API versions from recorded fixtures (`Tests/OpenLemmyKitTests/Fixtures`:
  `v3_*.json`, `v4_*.json`). The fixtures are real answers from public instances and contain
  public usernames from those instances.
- **Logic**: comment trees, NSFW policy, merged news feed, inbox read keys, settings backup,
  tracking parameters, Markdown blocks, password rules, person search, Lemmy links, erasing.
- **Storage**: `ChatArchive` (encryption, organisation, dropping messages, secret word),
  `DraftStore`, the token store.
- **Security guards**: `LocalAddress`, `RedirectGuard`, onion handling, `SafeLinks`, OAuth
  state and PKCE, Tor bridge line parsing (nothing that could break out of a control-protocol
  string gets through).
- **`NetworkPathTests` ("One way out")**: this test reads the app's and the kit's own source
  code. It fails if anything:
  - uses `AsyncImage`, `URLSession.shared` or `AVPlayer(url:)`;
  - makes a `URLSession(configuration:)` outside `HTTPClient.swift` and `ImagePipeline.swift`;
  - makes an `AVURLAsset(url:)` outside the video player and the attachment code;
  - adds a `WKWebView` outside the OAuth sign-in view;
  - opens links with `UIApplication.shared.open` or an `SFSafariViewController` outside
    `ExternalLinks.swift`, the one place that asks first when Tor is on.

  This is how "Tor covers everything" stays true as the code grows. **Do not loosen it to make
  a new feature pass.** Route the feature through `NetworkConfiguration` instead.

The app target has no unit tests. Anything worth testing is moved into the kit.

## Live tests (opt-in, read-only)

```sh
OPENLEMMY_LIVE=1 swift test                                   # lemmy.world (v3), voyager.lemmy.ml (v4)
OPENLEMMY_TOR_LIVE=1 swift test --filter "Tor live"           # starts the real Tor client
OPENLEMMY_TOR_BRIDGES_LIVE=1 swift test --filter "Tor bridges live"
OPENLEMMY_REDGIFS_LIVE=1 swift test --filter "RedGifs"
```

The Tor live test checks four things:

- check.torproject.org says `IsTor: true`;
- an IP-only request is refused, so there is no DNS leak;
- an instance and a picture load;
- "network off" really makes requests fail.

Run it after every Tor update (see [[Maintenance]]).

## The local test server

`scripts/testserver/` runs two throwaway instances in Docker, Lemmy 0.19 (API v3) and Lemmy 1.0
beta (API v4), plus a fake OpenID Connect service. Everything listens on 127.0.0.1 only. The
full guide is `scripts/testserver/README.md`. In short:

```sh
scripts/testserver/up.sh <simulator UDID>    # start; trusts the test CA in that one simulator only
python3 -I scripts/testserver/seed.py        # once: testmod, testuser, applicant, reports, OIDC
scripts/testserver/down.sh
```

- Addresses: `https://lemmy19.localhost`, `https://lemmy10.localhost`,
  `https://oidc.localhost`. `*.localhost` is the one exception `LocalAddress` allows.
- Passwords are random and live in `build/testserver/.env` (mode 600, git-ignored). They never
  go into chat or a commit. In the simulator, copy one with `xcrun simctl pbcopy`, paste it,
  then clear the clipboard.
- This is where moderator tools, admin tools, sign-up, captcha, OAuth, account deletion,
  settings that change read state, and blocks were tested. **OAuth was tested here only, never
  with a real provider**, at the owner's request.
- Known server quirks that look like app bugs are listed in its README: the slow x86 image under
  Rosetta, the 1.0-beta.3 captcha 404, no admin-report badge on 1.0, and so on.

## Manual and live tests with real accounts

The owner's rules for testing with their two real accounts:

- Messages between the two accounts are fine, as long as they are clearly test messages.
  Pictures marked "test" and a test PDF may be attached.
- Votes and saves are allowed in the owner's test community; clean them up afterwards. Posts
  there are marked as tests, then deleted.
- No messages or comments to other people. No reports on real instances. Avoid opening real
  posts or chats, which changes read state.
- Never type the real password, change the real profile picture without asking, solve a
  captcha, or remove the accounts from the simulator.

The checklist of what was tested where is kept outside the repository. Things that only a real phone can show remain the owner's to test:

- Face ID;
- the app lock after a real background;
- Tor on mobile data;
- saving to Photos;
- large-text accessibility;
- performance on long feeds.

## Before a commit

```sh
cd OpenLemmyKit && swift test 2>&1 | grep -aE "error:|Test run|✘"
```

- Build the app for the simulator, and click through what changed.
- Check that no test-server address, token or debug flag leaked into the sources (see
  [[Maintenance]] → leak check).
