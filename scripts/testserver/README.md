# Local test server

Two throwaway Lemmy instances and a fake sign-in service, for testing the moderator, admin
and OAuth screens without touching a real instance or a real account.

| Address | What it is |
| --- | --- |
| `https://lemmy19.localhost` | Lemmy 0.19, the app talks to it with API v3 |
| `https://lemmy10.localhost` | Lemmy 1.0 (beta), API v4 |
| `https://oidc.localhost` | A fake OpenID Connect service: its sign-in page takes any made-up name |

Everything listens on this Mac only (`127.0.0.1:443`). The two instances don't federate
with each other or with anyone else.

## Use

Docker Desktop must be running.

```sh
scripts/testserver/up.sh <simulator UDID>   # start; the UDID is optional
python3 -I scripts/testserver/seed.py       # once, after the first start
scripts/testserver/down.sh                  # stop; the data stays
```

- `up.sh` makes random passwords and the Lemmy configs in `build/testserver` on its first
  run (git ignores the folder; `.env` there is readable only by you), then starts the
  containers. Given a simulator's UDID it makes that simulator trust the test server's
  HTTPS certificate. It adds the certificate to that one simulator only, never to this Mac
  or to a phone.
- `seed.py` fills each instance with something to moderate. It adds:
  - `testmod`, moderator of `c/modtest`. Sign in with this account to test moderator tools.
  - `testuser`, who posts, comments and reports there.
  - `applicant`, a sign-up waiting for approval.
  - reports on a post, a comment and a private message; on 1.0 also on a community.
  - on 1.0, the "Fake OIDC (test)" sign-in.

  Running it again leaves a seeded instance alone.
- Every password is in `build/testserver/.env`. The admin account is `admin`. Never paste
  these passwords into chat or into a commit. In the simulator, copy one with
  `xcrun simctl pbcopy`, paste it, then clear the clipboard.
- To start over from empty instances, run `down.sh` and delete `build/testserver`.

## Testing OAuth sign-in

1. In the app, go to Add account → I already have an account.
2. Enter `lemmy10.localhost`, then choose "Continue with Fake OIDC (test)".
3. On the fake page, type any name, leave the claims box empty and press Sign-in.

The same name later signs in to the same account. A new name makes a new account. The
instance requires approval, so the new account waits until `admin` approves it under
Applications.

## Things that look like bugs but aren't

- **Lemmy 1.0 runs slowly at first.** Its image is built only for x86, so Docker runs it
  through Rosetta on Apple silicon (`platform: linux/amd64`).
- **`DANGER_FEDERATION_ALLOW_LOCAL_IP` is set on lemmy10.** Lemmy 1.0 refuses to call
  private addresses, which protects real instances from SSRF. Without this setting it
  can't reach the fake sign-in service inside Docker, and sign-in fails with "oauth token
  request send failed". Keep it on this test server only, never on a real instance.
- **On 1.0, a change to the site settings takes about a second to apply.** Lemmy caches
  them for that long. `seed.py` waits before it registers `applicant` for this reason.
- **Lemmy 1.0-beta.3 answers `GET /api/v4/account/auth/get_captcha` with an empty 404.**
  This is a server bug: the `/account/auth` route group catches the request before the
  `/account` route that should handle it. The app's request is correct, so captcha can't
  be tested on 1.0 here.
- **1.0 shows no admin-reports badge.** Its unread counts have only one report total, with
  no separate count for message or community reports.
- **A community ban with "Remove what they wrote" also removes the person's votes.** The
  scores of their posts drop to 0. This is expected.
