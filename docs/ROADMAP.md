# Roadmap beyond the API

Work that is not about covering a Lemmy endpoint (that list is in `API_COVERAGE.md`).

## NSFW content: who sees it, and where

**Done 2026-12-15** (Settings → Content and account). The app's choices are kept per account
on the device; "Show NSFW" and "Blur" are the account's own switches. Hide also clears
community pages in the app; search and profiles keep everything, blurred. Feeds reload by
themselves when a choice changes and once the account (with its follows) has loaded.

**Reworked 2026-12-21** to be clearer, all in one NSFW section:
- *Show NSFW content* (the account's `show_nsfw`, off by default as on Lemmy). Off hides
  every other NSFW setting.
- *Home feed*: show NSFW in All, Local and Subscribed or not; if shown, from all
  communities (the default) or only those you joined. Community pages, posts you open,
  profiles and search always show it.
- *Blur*: everywhere (the default), only in lists (home feed, profiles, search, saved
  posts: places that can come up in front of others; not a community's page or an opened
  post), or nowhere. On/off is the account's `blur_nsfw`. The old "don't blur in
  communities I joined" is gone: it lifted the blur in the home feed, where it matters most.
- *RedGifs* moved here from App settings, shown and used only while NSFW is on.
Older saved choices carry over (hide → home feed off; joined only → joined).

Raised 2026-12-14 after a first week on a real phone. The account has "show NSFW" on, so
NSFW posts from communities the user never joined land in the All and Local feeds. Reddit
only shows NSFW in the home feed from subreddits you joined. Adult content has a large
audience on Lemmy as on Reddit, so it must stay fully usable; but someone who never opened
an NSFW community should not meet it on the front page.

Lemmy itself only knows two switches per account: `show_nsfw` (the server leaves NSFW out
of every list when off) and `blur_nsfw`. Anything finer has to be done in the app.

Plan, all as app settings (per account, stored on the device):

- **NSFW in feeds:**
  - *Hide everywhere*: what `show_nsfw = false` does, but without changing the account.
  - *Only from communities I joined* (the default when the account shows NSFW): in All and
    Local, drop NSFW posts whose community is not in the account's follows. A community's
    own page and search still show everything.
  - *Show all*: today's behaviour.
- **Blur:** on or off, with an extra choice to not blur in communities you joined.
- **Server switches:** show and change `show_nsfw` / `blur_nsfw` from the same screen
  (that part belongs to Phase 3, "All account settings").

Things to get right:

- Filtering in the app makes pages shorter. When a page comes back mostly filtered, the
  feed must fetch the next page by itself instead of showing a near-empty list.
- The follows list must be current (it changes on join/leave in the app, and on the web).
- Profiles and comment links can still lead to NSFW posts; they keep the blur.

## Videos and GIFs posted as links

Many NSFW (and some ordinary) posts are links to video hosts such as redgifs, imgur
(`.gifv`) or streamable. Today they show as a link card, so the clip opens in the browser.
Reddit plays them in the feed.

✅ 2026-12-19: step 1 is done. Direct `.mp4` / `.mov` / `.m4v` posts (and plain-file
`embed_video_url`s) play inside the post after a tap: the file is downloaded through
`VideoStore` (same network setting as the API, no cookies, 200 MB limit, kept files trimmed
to 500 MB) and the player only gets the local file. WebM and pages such as YouTube stay link
cards. GIFs, APNG and animated WebP play in posts and Markdown, following the account's
"animated images" setting and Reduce Motion.

✅ 2026-12-20: steps 2 and 4. Imgur `.gifv` links play as the `.mp4` beside them on
i.imgur.com (no other host is contacted). Other web links open in a Safari view inside the
app (Settings → App settings → Open links in the app). With Tor on they never do: Safari
views and the browser don't use the app's Tor, so the app asks first and offers only the
browser.

✅ 2026-12-20: step 3. RedGifs links can play in the post, if turned on (now in the NSFW settings)
(off by default; the setting names api.redgifs.com and media.redgifs.com). The guest token
stays in memory, requests keep no cookies and take the app's network setting, and only `.mp4`
files on redgifs.com hosts are fetched. RedGifs is blocked in some countries (Turkey among
them, by DNS); there it works with Tor on. Checked live through Tor
(`OPENLEMMY_TOR_LIVE=1 OPENLEMMY_REDGIFS_LIVE=1 swift test --filter "Tor live"`).

Possible approaches, cheapest first:

1. **Use what Lemmy already gives.** Posts can carry `url_content_type` and
   `embed_video_url` (from the server's link preview). When the content type is a video,
   or there is an embed video URL that is a plain video file, play it inline with the
   system player. Needs these fields decoded in the kit first.
2. **Known hosts, rewritten.** Imgur `.gifv` → `.mp4` on the same host; direct `.mp4` /
   `.webm` links play as they are.
3. **Hosts that need their own API** (redgifs gives a short-lived token, then the
   video address). Works, but it means the app talks to a third party on the user's
   behalf. Make it a setting, off by default, and say which site it contacts.
4. **Fallback:** open the link in an in-app browser sheet rather than leaving the app.

All of it keeps the NSFW blur: the video does not load until the blur is lifted, and it
starts muted.

## Post page

✅ 2026-12-21, the first step of the interface rework. A post opened from a list (home, a
community, a profile, saved posts, history, a multi-community) is a page of its own: swipe up
for the list's next post, down for the one before, as in short-video apps. The tab bar hides.
The picture runs edge to edge; with no text it takes the room left. Text is cut to what fits,
with "Read more" opening all of it. The "…" (share, hide, report, block, edit, delete, moderate)
sits in the top bar; the old sort button there moved into the comments. Comments open from
the comment button as a sheet over the post (half height, pulled up for all of it), with the
sort at its top and a glass "Add a comment" at its bottom. A post opened from a link or the
inbox shows alone; a link to one comment opens its thread at once.

The top bar shows the community with its server small beneath (tap it to open the
community) and a bright "…"; over the title sits only who posted it, as u/name with their
picture and how long ago (tap it for the profile; their server shows there). A picture or
video post puts the picture in the middle and who posted it, the title and a little text
under it, just over the buttons. A link or text post reads from the top instead: title,
link card, a faint line, the text, and a faint line over the buttons.

Tapping the picture opens it full screen, zooming out of the post: pinch or double-tap to
zoom (double-tap zooms on the tapped spot), drag a zoomed picture around, pull down or tap ✕
to close; a single tap hides the buttons. Pictures inside a post's text and in comments open
the same way (from the comments page too), unless they are still blurred or waiting for a tap.

## Accounts on the You tab, saving media, media search

The You tab shows the signed-in person's picture (their initial on a colour when they have
none; guests keep the plain icon), ringed when the tab is selected. Holding the tab opens the
saved accounts over it with "Add account" on top: slide the finger up to one and let go to
switch, without lifting in between; let go on the tab itself and the list stays for a tap.
The tab bar is UIKit's, so the hold is a long-press recognizer added to it, limited to the
You item. Sliding over the bar also makes iOS pick the tab under the finger, so after the hold
the app goes back to the tab it was on.

A picture or video post's "…" menu and the full-screen viewer have "Save to Photos". Pictures
are fetched again at full size through the app's network setting (Tor too); WebP and AVIF,
which Photos may not take, are saved as JPEG. Videos come from the same store playing uses.
Only add-only access is asked for.

Search has a Media tab: posts matching the words that are a picture or a video, as a grid.
Lemmy can't filter search by that, so ordinary post pages are read and cut down; up to four
pages are read at a time to fill a screen.

The post buttons sit in three grey pills of one height: votes, comments, and save with share
(split by a faint line like the votes). The comment pill in a list opens the comments over
the list, without opening the post. The comments sheet is plain black (white in light mode),
not glass; only the "Add a comment" bar stays glass. The tab bar marks the chosen tab in white.

## Writing, attachments, colours

Every text box (posts, comments, messages, bio) has one tool row: a paperclip for pictures and
videos (from Photos or Files), a spoiler button, emoji, and an eye at the side that switches
to the preview. Pictures lose location and camera details before upload; videos are copied
to MP4 without their metadata (not re-encoded). Lemmy's picture server (pict-rs) takes no
audio, and video only when the instance allows it. In a new post the first attachment becomes
the post's own picture or video if there is no link. An attachment taken out of the text again
stays on the instance; My uploads lists it for deleting.

Lemmy has no spoiler flag for posts (only NSFW and tags). Spoilers are a text block,
`::: spoiler Title` … `:::`, which the app shows closed until tapped, so there is no blur
setting for them.

The accent colour is chosen under App → Appearance; by default it follows the tab bar (white,
black in light mode). Switches stay green when the accent is too light for them, and text on
your own chat bubbles turns black on a light accent. The profile editor can make a banner or
profile picture from a single colour (uploaded as a plain PNG).

On a profile, the picture gets a thin ring only when its edge is close in colour to the
banner corner behind it or to the page (worked out once per picture, banner and theme).

Tor's mark in the app is a single-colour, faded drawing of the Tor Browser logo, drawn for
OpenLemmy rather than copied from Tor's files. Before the store release, check the Tor
Project's trademark FAQ for using the mark in a third-party app.

Settings, Saved, Activity (was History) and the composers use a plain black/white background
instead of glass. Opening a post from search results lets you swipe on to the next results.

### Later: previews for video sites

YouTube and other video links still show as a plain link card. The plan is to list the most
shared services on Lemmy (YouTube, PeerTube, Vimeo, Streamable, Twitch clips…) and add a
preview for each — while keeping in mind that loading their players shares your address with
them, so it should ask first or follow the "pictures from other sites" switch.

## Messages tab

Private messages have their own tab (paper plane, next to Home). The old Inbox is now
Notifications (bell): replies, mentions and moderator notes only. Each tab has its own badge.

- **What Lemmy itself supports:** one-to-one messages only; edit, delete, report and block.
  Pictures and videos are uploaded to the sender's instance and sent as links. There are no
  group chats, voice messages, typing indicators, reactions or message search on the server,
  and read state is not reliably passed between instances. Messages are not end-to-end
  encrypted: both instances' admins can read them.
- **Done on this phone only, never synced:** pin, star, mute, archive, folders, hiding behind
  a secret word, Face ID lock for the whole tab and for single chats. Other apps and the
  website still show everything; the settings say so.
- **Badge:** counted from the downloaded chats; hidden, muted and archived chats are left
  out, so the badge never gives a hidden chat away. The server's count only decides when to
  fetch new messages.
- **Local copy (`ChatArchive`):** one file per account in Application Support/Chats, named by
  a hash of the account, AES-GCM encrypted with a key kept in the keychain
  (this device only), excluded from backups, complete file protection. Deleting the copy keeps
  pins and folders. "Keep messages on this phone" off keeps them in memory only.
- **Secret word:** stored as a PBKDF2-SHA256 hash (200,000 rounds, random salt) in the
  keychain; typing it into search and tapping Search shows the hidden chats until the app
  goes to the background. Removing the word (after Face ID) unhides everything.
- **Search:** names and message text, over the downloaded copy. The whole history is read on
  first open (up to 100 pages), then only the newest page.
- **Notifications "mark all read"** marks the shown notifications one by one, because the
  server's call would also mark private messages read.
- **To test with real accounts later:** full download on an account with many messages, the
  badge after a new message arrives, Face ID lock on a real phone, v4 unread counts, and
  that opening a chat updates the badge.

## Settings layout and privacy switches

✅ 2026-12-21. Settings has one page per subject instead of "Content and account", "Account
settings" and "App settings" overlapping: Content (feed defaults, hide read, NSFW, filters,
display, blocking), Account (instance, email, security, bot, web defaults, sign out and
delete), Notifications (email; the app sends no push notifications, so nothing goes through
Apple's servers), Privacy, Tor and App (theme, links, gestures).

Privacy adds, all kept on the device:
- App lock (Face ID, Touch ID, Optic ID or the passcode), asked once each time the app comes
  forward; after Cancel an Unlock button stays. The lock and the app-switcher cover sit in a
  window of their own, above sheets too, and hide the app from VoiceOver while locked.
- Tracking tags (utm_*, fbclid, gclid, and per-site ones such as YouTube's `si`) come off links
  you open or post (`TrackingParameters`, tested).
- "Load pictures from other sites" off: only pictures on your instance (or its subdomains)
  load by themselves; large ones offer a button, small ones stay blank.
- Clearing kept pictures and videos (and the system web cache).
- Notes on what Lemmy itself records: read marks, who voted, and that uploads lose metadata.

Not yet: push notifications. If they come, they need a relay server, and a "blind" mode that
only says "something new" belongs on the Notifications page.

## Privacy: separate identities and Tor

Decided 2026-12-14, after testing delete and erase on a real account.

**Why this matters.** On Lemmy you cannot wipe your footprint. Deleting is a soft delete:
the server keeps the post or comment, and the app's "Delete and erase" can only overwrite
the text with "[deleted]" — the empty item, its date, its community and your name on it
stay. Other instances keep their own federated copies and may never apply the edit. Votes
are visible to admins (and on some versions to moderators). Only an admin can purge, and
deleting the account purges only on your home instance. So the one thing that really
protects someone is not tying the account to them in the first place: a name that says
nothing about them, and a connection that does not reveal where they are.

Not everyone needs this (a real name is fine for many people), but some users will, and
both features must be there from the first screen, not added after an account exists.

### Random username generator (sign up)

✅ Done with sign up (2026-12-16).

- A "Generate" button next to the username field, and a fresh suggestion already filled in
  when the user picks "Private account" at the start of sign up.
- Made on the device with the system's secure random generator; nothing is sent anywhere
  until the user submits.
- Style: two common words plus digits (e.g. `quiet_harbor_482`) from a word list bundled
  with the app, so every user draws from the same list and the name says nothing about
  their language or location. Optional plain random letters and digits.
- Follows Lemmy's rules: letters, digits and `_`, at least 3 characters, no longer than
  the instance allows (read `actor_name_max_length` from the site info; default 20).
- If the server answers that the name is taken, generate a new one and say so.
- A different name for every instance by default; warn when the user reuses one.
- The same screen suggests leaving display name, avatar, bio and email empty where the
  instance allows it, and explains why (an email address is the usual link back to a
  person).

### "Connect over Tor" switch

✅ 2026-12-19: done. Tor 0.4.9 is built into the app from signed sources
(`scripts/tor/build-tor.sh`; how to keep it updated: [TOR.md](TOR.md)). The switch is on the
welcome screen and in Settings → Tor; while Tor connects the app shows a waiting screen and
the network is blocked. Settings → Tor has "Check connection" and "New identity". OAuth is
not offered while Tor is on, and links leaving the app ask first.

✅ 2026-12-20: `.onion` instances and the browser-check error. An instance's onion address
(for example the one in lemmy.blahaj.zone's `Onion-Location` header) can be typed in like any
other; it is spoken to over `http://` inside Tor, and App Transport Security allows plain HTTP
for `.onion` only. Without Tor, requests to onion addresses fail before anything goes out.
When Cloudflare or DDoS-Guard answers with a challenge page, the app says so and suggests New
identity or turning Tor off for that instance. 

✅ 2026-12-20: bridges. Snowflake, Tor Browser's built-in obfs4 bridges, or pasted lines
(Settings → Tor → Bridges, also on the connecting screen). Built from the Tor Project's signed
lyrebird by `scripts/tor/build-bridges.sh`; details in [TOR.md](TOR.md). The original plan:

- **Available from the very first launch**, on the welcome screen before any instance is
  contacted (the instance list and site info are requests too). It can also be changed
  later in settings; changing it closes every open connection.
- **Everything goes through Tor, or nothing goes out.** The app must fail closed: if Tor
  is not connected yet, requests wait or fail with a clear message; they never fall back
  to a direct connection.
- **How:** run Tor inside the app (Arti, the Rust Tor client, or Tor.framework as Onion
  Browser does; both licences fit GPL-3) and send traffic through its local SOCKS5 proxy
  with `URLSessionConfiguration.proxyConfigurations` (iOS 17+). Host names are resolved by
  Tor, not by the phone, so there are no DNS leaks. Connect to an instance's `.onion`
  address when it publishes one.
- **Every request has to use that one session.** Today the API already goes through
  `HTTPClient.makeSession()`, but images load with SwiftUI's `AsyncImage`
  (`URLSession.shared`), which would bypass Tor. Before shipping the switch:
  - ✅ (2026-12-19) `AsyncImage` is replaced by `RemoteImage` / `ImagePipeline`, which use a
    session from `NetworkConfiguration` (no cookies, own disk cache, decoded at the shown
    size). A kit test (`NetworkPathTests`) fails if any code adds `AsyncImage`,
    `URLSession.shared`, its own `URLSession` or a new web view;
  - the OAuth sign-in page is a `WKWebView`: give its data store the same proxy
    (`WKWebsiteDataStore.proxyConfigurations`) or turn OAuth off while Tor is on;
  - image uploads, link previews, video and any third-party host (imgur, redgifs) go
    through the same session;
  - links opened from posts leave the app (Safari does not use the app's Tor). With Tor on,
    ask first and say the link will open without Tor, or offer to copy it instead.
- **Proving it works** (part of the feature, not an afterthought):
  - a "Check connection" button that asks `check.torproject.org/api/ip` through the
    session and shows `IsTor: true` and the exit address;
  - a kit test that fails if any code builds a `URLSession` outside the one factory, plus
    a check that the app has no `AsyncImage` / `URLSession.shared` left;
  - a debug-only network log that marks every request as Tor or direct, checked by hand on
    a phone with Tor on while scrolling feeds, opening images, posting, uploading and
    signing in;
  - with Tor on and Tor stopped on purpose, nothing loads (fail closed).
- **Known costs to explain in the app:** the first connection takes several seconds, and
  some instances block or challenge Tor exits (Cloudflare). Show that as its own error, not
  as "instance down", and suggest an instance that accepts Tor.
