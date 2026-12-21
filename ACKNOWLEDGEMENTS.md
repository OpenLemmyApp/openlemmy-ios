# Licences and Acknowledgements

OpenLemmy stands on the work of many people. Thank you.

## The app

OpenLemmy's source code is © its contributors and licensed under the
**GNU General Public License v3.0** ([LICENSE](LICENSE)). You can read, build, change and
share it: <https://github.com/OpenLemmyApp/openlemmy-ios>.

## Lemmy

[Lemmy](https://join-lemmy.org) is free software by the Lemmy developers (AGPL-3.0).
OpenLemmy talks to Lemmy instances through Lemmy's public API. OpenLemmy is an
independent project, not made or endorsed by the Lemmy project.

## Artwork

- **The lemming** (app icon, alternate icons, logos, My Lemming parts, and every lemming
  picture the app makes) is based on the **Lemmy logo by Andy Cuccaro**, licensed
  [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/), from
  <https://github.com/LemmyNet/lemmy>. Changes: split into layers, outlines removed,
  recoloured, new parts (eyes, mouths, cheeks, glasses, hats) drawn on top, Liquid Glass
  effects added. These works are shared under **CC BY-SA 4.0** as well, not under the GPL.
- **The Lemmy mark** in the side menu: the Lemmy logo by Andy Cuccaro (CC BY-SA 4.0),
  redrawn in one colour with thicker lines. CC BY-SA 4.0.
- **Inter** typeface, used in the logos (turned into outlines): © The Inter Project
  Authors, [SIL Open Font License 1.1](https://openfontlicense.org).
- **GitHub mark** (Octicons `mark-github`): © GitHub, Inc., MIT licence. GitHub and its
  logo are trademarks of GitHub, Inc.
- Symbols: Apple's SF Symbols, used under Apple's licence for apps on Apple platforms.

Details and the scripts that draw the artwork are in `design/ATTRIBUTION.md`.

## Built into the app

These are compiled into the app from their signed source releases. Their full licence
texts ship inside the app (Settings → About OpenLemmy → "Built into the app") and are in
`OpenLemmy/Resources/Licenses/`.

| Component | Version | Licence | Used for |
| --- | --- | --- | --- |
| [Tor](https://www.torproject.org) | 0.4.9.18 | BSD 3-Clause | Built-in Tor |
| [OpenSSL](https://www.openssl.org) | 3.5.10 | Apache 2.0 | Tor's encryption |
| [libevent](https://libevent.org) | 2.1.13-stable | BSD 3-Clause | Tor's networking |
| [lyrebird](https://gitlab.torproject.org/tpo/anti-censorship/pluggable-transports/lyrebird) (obfs4, Snowflake) | 0.10.1 | BSD 3-Clause | Tor bridges |
| [Go](https://go.dev) runtime and modules linked into lyrebird | see `bridges.txt` | BSD and others, listed in `bridges.txt` | Tor bridges |

The Tor Project's built-in bridge lines come from Tor Browser.

The rest of the app uses only Apple's system frameworks. There are no other third-party
libraries and no third-party SDKs.

## Services

- **Weather and town search:** [Open-Meteo](https://open-meteo.com), data licensed
  [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Weather data by Open-Meteo.com.
- **News:** the News page shows posts from public Lemmy communities chosen by hand; every
  post belongs to its author and instance.

## Thanks

To the Lemmy developers, the instance admins and moderators who keep the Fediverse
running, the Tor Project, and everyone who writes on Lemmy.
