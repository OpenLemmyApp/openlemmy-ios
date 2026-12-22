# API versions

Lemmy has two HTTP APIs in use today:

| Lemmy | API | Path | Client in the kit |
| --- | --- | --- | --- |
| 0.19.x | v3 | `/api/v3` | `API/V3/LemmyV3Client.swift` |
| 1.0 and later | v4 | `/api/v4` | `API/V4/LemmyV4Client.swift` |

Most instances still ran 0.19 when the app was written. 1.0 adds a lot (OAuth, notifications
in one list, post tags, private communities, multi-communities, keyword blocks, invites,
warnings), so both are first-class.

## One protocol for the screens

`API/LemmyClient.swift` defines `protocol LemmyClient` with about 145 methods: instance and
account, feeds, posts, comments, inbox, messages, communities, search, moderation and
administration. **Screens never see a wire type or a version number.** They call the protocol
and get the version-independent models from `Models/`.

- Each client has its own private wire types (`Codable` structs shaped like the JSON) and
  maps them into the shared models. A field one version lacks becomes `nil` or a sensible
  default in the model.
- A call a version cannot do throws `LemmyError.unsupported`. Screens hide those features
  by checking the instance's API version first. Where 0.19 can do the same thing another
  way, the v3 client does it that way instead:
  - **Random community.** v3 has no such call, so the client picks one from the directory.
  - **Profile pictures.** 0.19 has no profile-image endpoint, so the client uploads the
    picture and then points the setting at it.
  - **Pictures** are uploaded to `/pictrs/image`, outside `/api/v3`.
- `authenticated(with:)` returns a copy of the client that sends a token. Clients are
  values: switching accounts makes a new one, and nothing is shared between them.

## Paging: one cursor for both

v4 pages with opaque cursors. v3 pages by number. The shared type is
`Page<Item> { items, nextCursor }`. **The v3 client sends the page number as the cursor
string**, so every list in the app pages the same way. One detail: on v4, an empty page can
still carry a cursor, so the client stops there rather than loop forever.

## Finding out the version: `LemmyConnector`

`API/LemmyConnector.swift`:

1. `normalizeHost` cleans up what was typed: `https://Lemmy.World/c/memes` becomes
   `lemmy.world`. A mistyped onion address is refused here, so it is never looked up as an
   ordinary name.
2. `connect(to:)` asks `GET /api/v3/site` for the version. **Lemmy 1.0 still answers on
   `/api/v3`**, so one probe works for both versions.
3. `apiVersion(forServerVersion:)` gives versions from `1.0` up the v4 client and everything
   older v3.
4. The account remembers its `apiVersion`, so later launches build the client without the
   probe (`client(host:apiVersion:token:)`). `AppModel.refreshSession` notices when an
   instance has upgraded and switches the account to v4.

The connector also owns the `URLSession` for its network setting (direct or Tor).
`invalidate()` cancels everything in flight when the network changes.
`checkTor()` asks check.torproject.org whether requests arrive through Tor. It runs only when
the user taps "Check connection", because it contacts a site other than the instance.

## Errors

`Networking/LemmyError.swift`:

- `.server(code:message:status:)`: Lemmy's own error codes (`incorrect_login`,
  `missing_totp_token`, `registration_username_required`, …). Screens match on the code
  for the messages that need care.
- `.transport`: no connection, timeout or TLS failure. `.decoding`: an unexpected answer.
  For requests that change something, both mean "it may have happened". See
  [[Architecture]] → patterns.
- `.browserCheck(host:)`: Cloudflare or a similar service wanted a browser challenge instead
  of answering. This happens most often through Tor, and the app says so instead of showing
  raw HTML.
- `.unsupported`, `.notLoggedIn`, `.invalidInstance`, `.http(status:)`.

## Things that differ between versions and matter to screens

- **Inbox.** 0.19 has separate replies, mentions and messages lists, each with its own read
  call. 1.0 has one notifications list. `InboxReadKey` (`reply`, `mention`, `message`,
  `notification`) tells the client which call marks an item read. The message archive stores
  this per message as well (`readKind`, `readID`).
- **Blocking an instance.** 1.0 can block an instance's communities, its people, or both. 0.19
  blocks only its communities. `BlockedInstance` carries both flags.
- **Bans.** 1.0 can remove what a banned person wrote and can set an end date for instance
  bans. 0.19 instance bans last until they are lifted.
- **Hidden and read history, the people directory, multi-communities, post tags, keyword
  blocks, invites, warnings, comment locks, community reports, private communities and join
  requests** exist on 1.0 only. Screens show them only there.
- **Settings.** Some account settings appeared in 0.19.4 and are `nil` before it.

The complete endpoint list with its status is in
[docs/API_COVERAGE.md](https://github.com/OpenLemmyApp/openlemmy-ios/blob/main/docs/API_COVERAGE.md). It was taken from lemmy-js-client's
`release/v0.19` branch and `main`.

## Adding another server type

PieFed or another Lemmy-like server would get its own `LemmyClient` implementation that maps
into the same models, and the connector would need to tell the server types apart. Nothing in
the app target should need to change, except hiding features the new server lacks.
