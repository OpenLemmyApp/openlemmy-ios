# Tor

OpenLemmy has Tor **built in**. There is no Orbot and no VPN profile. The owner asked for it
this way: a privacy feature that depends on another app is one most people never set up.

The full technical guide, which is the source of truth for updating Tor, is
**[docs/TOR.md](https://github.com/OpenLemmyApp/openlemmy-ios/blob/main/docs/TOR.md)**. This page is the overview. The routine steps are also listed on
[[Maintenance]].

## Why Tor at all

Lemmy cannot erase your footprint. Posts federate to other instances, deletes only hide, and
each instance sees your IP address. For people who need to keep an account apart from their
real identity, Tor and an unlinked username (see the generator on
[[Accounts and sign-in|Accounts-and-Sign-In]]) are the tools that work. The switch is offered
on the very first screen, before any instance is contacted.

## How it is built

- Tor, OpenSSL 3.5 (LTS) and libevent are **compiled on our own machine from signed
  sources** by `scripts/tor/build-tor.sh`. Versions, SHA-256 checksums and signer
  fingerprints are pinned in the script, and the signers' public keys are in
  `scripts/tor/keys/`. No prebuilt binary from anyone else goes in, because builds of Tor
  for iOS are not reproducible, so a binary from someone else cannot be checked.
- It is a client-only build: no relay or directory-authority modules, no lzma or zstd, and
  OpenSSL without apps, engines, QUIC or legacy ciphers.
- The result is `OpenLemmyKit/Vendor/CTor.xcframework`. It is **not in git**. Run the script
  once after cloning, or the package will not resolve.
- **Bridges.** obfs4 and Snowflake come from the Tor Project's signed lyrebird, built by
  `scripts/tor/build-bridges.sh` (needs Go). That gives `CPT.xcframework`, with a small
  piece of Go glue (`scripts/tor/pt/openlemmy_pt.go`) that runs the transports inside the
  app. This, too, is built locally and not in git.

## How it runs

`OpenLemmyKit/Sources/OpenLemmyTor/TorService.swift`, driven by `OpenLemmy/App/TorModel.swift`:

- Tor starts on a thread of its own, with an owning, already-authenticated control
  connection. **Tor can start only once per process** (`tor_api.h`), so "off" does not stop
  it. Off sets `DisableNetwork 1`, which closes every connection; on sets it back and waits
  for a circuit.
- Options:
  - `SocksPort 127.0.0.1:auto IsolateDestAddr`: loopback only, a port picked by the system,
    and a separate circuit for each destination host.
  - `SafeSocks 1`: requests that carry an IP address instead of a name are refused. If the
    phone ever resolved a name itself (a DNS leak), the request would fail.
  - `ClientOnly`, `AvoidDiskWrites`.
- The data directory is `Application Support/Tor`, readable only by the app and not backed up.
  Guard relays and the directory cache are kept there, so the next start is much faster.
- **Fail-closed.** While the switch is on and Tor is not ready, `AppModel`'s network is
  `.blocked` and `TorConnectingView` covers the app. Every service (API, pictures, videos,
  weather, documents) is configured with the same network, and the sessions use the SOCKS
  proxy with no failover. Nothing ever goes out directly.
- **Changing bridges while connected** turns the network off, sets the new bridges, and turns
  it on again, so no connection made without them stays open.
- **New identity** asks Tor for new circuits for everything that follows.
- **Check connection** (Settings → Tor) asks check.torproject.org through the app's own
  session and shows `IsTor` and the exit IP.

## What is turned off with Tor on

- OAuth sign-in. It is a web view, and WebKit has been shown to leak the real address past an
  app's proxy.
- The Safari view. Links that leave the app ask first and offer only the browser, or copying
  the link.
- Onion addresses work *only* with Tor on. Without it they are refused before any DNS lookup.

## Bridges

Settings → Tor → Bridges (also offered on the connecting screen, because where Tor is blocked
a bridge is the way in):

- **None**: straight to the Tor network.
- **Snowflake**: through volunteer proxies, with the built-in Snowflake bridges.
- **obfs4**: Tor Browser's built-in obfs4 bridges (`BuiltInBridges.swift`, copied from
  rdsys-admin at the commit Tor Browser pins).
- **Custom**: lines pasted from bridges.torproject.org. `TorBridges.parse` accepts only obfs4
  and Snowflake lines, and only characters that cannot change the meaning of the control
  command: no quotes, backslashes or control characters.

When bridges are on, Tor uses them from the first moment. It never contacts the Tor network
directly first.

## Known limits

- iOS pauses the app in the background, and Tor with it. The first requests after coming
  back can be slow.
- Accounts on the same instance share a circuit: isolation is by destination, not by account.
- Some instances sit behind Cloudflare or DDoS-Guard and challenge Tor. The app recognises the
  challenge (`LemmyError.browserCheck`) and suggests New identity or using that instance
  without Tor.
- Not done: webtunnel, meek and Conjure; asking for bridges from inside the app (Moat);
  choosing exit countries.

## Maintenance in one paragraph

Update Tor, OpenSSL and libevent **at once on a security advisory, otherwise about monthly,
and before every App Store release**. Follow Tor Browser for lyrebird and the built-in bridges.
Never add a new signing key without confirming it on the project's official pages: an
unexplained new key is exactly what a compromised download would look like. Watch Tor's
support window, because a client that falls too far behind stops connecting. The biggest
long-term item is **Arti** (Tor in Rust) replacing C tor for clients. Only `TorService.swift`
and the build script should need to change for that. Step-by-step instructions are in
[docs/TOR.md](https://github.com/OpenLemmyApp/openlemmy-ios/blob/main/docs/TOR.md).
