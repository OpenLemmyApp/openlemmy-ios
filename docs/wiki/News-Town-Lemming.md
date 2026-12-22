# News, My Town and My Lemming

These three pages are reached from the side menu. They are not Lemmy features; they are small
things that make the app pleasant to open every day.

## News

`Features/Daily/NewsView.swift` and kit `Models/NewsDesk.swift`.

Lemmy has no topics, so **the communities for each topic are chosen by hand** in `NewsTopic`:

- World, your region, Technology, Science, Business, Sports, Gaming, Entertainment, Good news.
- **Your region** comes from My Town's country, or else the device's region. Lists exist for a
  few countries (`regionalCommunities(country:)`). European countries without their own list
  fall back to Europe's. Elsewhere the topic is empty and says so.
- Order: **Latest** or **Top today**.

**How the feed is merged** (`MergedPostPager`):

- Each community's posts come in their own order. The pager keeps a few posts from each and
  always hands out the one that comes first among them, so the merged feed is in the same order
  a single community's would be.
- A post can show up twice (crossposted or pinned), so it is handed out once.
- Pinned posts are skipped: they lead a community's page whatever their age, and they are
  notices about the community, not news.
- A community that fails (closed, unknown to your instance, its instance down) is **left out
  and named under the feed**. Only when every one fails does the page fail.
- Posts go through the same feed rules as the front page (NSFW, blocks, read), because these
  are communities the app picked, not the user.
- Everything is read through the active account's instance, so you can vote and comment.

**Maintenance:** the lists were picked on 2026-12-21 from the communities with the most
followers that had posted in the days before, as seen from lemmy.world. They go stale as
communities close or move. How to refresh them is on [[Maintenance]].

## My Town

`Features/Daily/MyTownView.swift` and kit `Networking/OpenMeteo.swift`.

- Pick a town by name (`TownPicker`, debounced). The search goes to **Open-Meteo**, which needs
  no key and no account, and only once a town is being searched for.
- The page shows the town's clock to the second, how far it is ahead of or behind you, today's
  weather and a few days ahead. Temperatures are in °F where the region uses it, and "-0°" never
  shows.
- It also shows communities about the town, from a Lemmy search for its name.
- The town is kept on this phone only (`TownPrefs`). Weather is cached for 15 minutes
  (`WeatherCache`), so coming back to the page doesn't ask again at once.
- Open-Meteo goes through the app's network setting like everything else, so Tor covers it.

## My Lemming

`Features/Daily/MyLemmingView.swift` and kit `Models/LemmingLook.swift`.

- A lemming made from parts: fur, eye colour, eyes, mouth, cheeks, glasses, hat, and, for the
  card, background and texture. `LemmingEditor` has a live preview and a dice button for a
  random one.
- The lemming is big on a black page. It blinks now and then, unless Reduce Motion is on.
- **Weather**: none, rain, snow, or the real weather of the town picked in My Town
  (`LemmingWeather.myTown`, which uses My Town's cache when it is fresh).
- **Sharing** (`LemmingPicture`, drawn as PNG only when the share sheet asks):
  - the head alone;
  - a **card**, 1080×1350, the shape social apps show whole, with the lemming, its accounts and
    the app's name. Accounts can be left off the card;
  - a square **profile picture**, with room around the head so a round crop doesn't cut the
    ears.
- In chats, the paperclip offers the card (see [[Messages]]).
- Everything is kept on this phone only (`LemmingPrefs`).

**Where the parts come from:** `design/make_lemming.py` draws them from the app icon's lemming,
which itself comes from the Lemmy logo (CC BY-SA 4.0).

- `python3 design/make_lemming.py app` writes the layers into
  `OpenLemmy/Resources/Assets.xcassets/Lemming`.
- `… web` writes the heads for the website.
- With no argument it draws a sample sheet (`design/lemming/parts-sheet.png`).

The card's background colours match `BACKGROUNDS` in that script. See
[[Building and releasing|Building-and-Releasing]].
