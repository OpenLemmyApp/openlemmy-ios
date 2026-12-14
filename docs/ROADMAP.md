# Roadmap beyond the API

Work that is not about covering a Lemmy endpoint (that list is in `API_COVERAGE.md`).

## NSFW content: who sees it, and where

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
