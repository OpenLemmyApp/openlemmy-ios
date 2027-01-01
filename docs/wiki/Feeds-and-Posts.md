# Feeds and posts

## The Home tab

`Features/Home/HomeView.swift`:

- **Header.** Menu button, a hand-drawn search bar (the lemming sits where the magnifying
  glass would be) and "+". Like Reddit's, the search bar slides away while reading down and
  comes back on scrolling up (`HeaderScrollTracker`: 24 points each way, and it always shows
  near the top). The menu and "+" buttons stay, floating over the posts.
  - The search bar is drawn by hand rather than with the system search field, so it can grow
    features later.
  - The header uses no `scrollEdgeEffectStyle(.hard)`, because on iOS 26 that region swallowed
    taps on the content just below the bar.
- **Tapping Home again** goes back to the feed if a page is open, then to the top. At the top,
  it loads fresh posts.
- **Side menu** (`SideMenu.swift`): swipe right from the left edge or tap the menu button.
  It holds the feeds (Subscribed, Local, All, News, My Town, My Lemming), moderation and admin
  entries with badges, and your communities, sorted. Sections fold and stay as left; About
  starts folded. There is also a random community button, which offers NSFW only to accounts
  that show it. Five pulls past the end of the menu, each let go before the next, uncover a
  hidden Unix-time page (`UnixTimeView`). It is gone again once used.
- **Start feed.** All unless Settings → App says otherwise. Subscribed is empty for a new
  account, and a guest has nothing to be subscribed to.

## `FeedModel`: one scrolling list of posts

`Features/Feed/FeedModel.swift` serves every list of posts: home feeds, a community, a
multi-community, a person's posts, saved posts, history, search results and News.

- **Cursor paging** (see [[API versions|API-Versions]]).
- **What a feed leaves out** (`shows(_:policy:)`):
  - deleted posts (Lemmy still lists your own deleted posts to you, so you could restore them);
  - hidden posts;
  - read posts, with "Hide read posts" on;
  - posts the [NSFW policy](#nsfw) keeps off the front page;
  - posts by people, communities or instances you blocked (`AppModel.isHidden`).

  Lists such as saved posts or history show everything they are given.
- When a whole page is left out, the model fetches on (a few pages at most). Otherwise there
  would be nothing to scroll to, so nothing would ask for the next page.
  `NoUnreadPostsView` explains an empty feed whose posts were all read.
- **Optimistic actions**: `vote`, `toggleSave` and `hide`, with rollback on failure.
- `replace(_:)` applies a change made elsewhere. A post its author deleted, or you hid, leaves
  the list. A post you just read stays until the next refresh, so it does not vanish under
  your thumb.

## Post card

`Features/Feed/PostCard.swift`, laid out like a Reddit card: community and author, title, tags
(`PostTagList`), flags (NSFW, locked, pinned, removed), media, and the action bar.

- The **vote pill** is split like Reddit's: up and score on one side, down on the other. Up is
  orange and down is indigo. Save and share share a second pill.
- A text post shows its first picture like an image post (`Markdown.firstImage`), but only
  from outside quotes and spoilers, which hide it on purpose.
- **Swipe actions** (`SwipeActions.swift`, on by default): swipe right to vote (a full swipe
  upvotes), left to save or hide (a full swipe saves). Swiping again on the same vote takes it
  back.
- The "…" menu (`Features/Safety/PostMenu.swift`):
  - for everyone: save, share, copy link, save media to Photos, hide, mark read;
  - on others' posts: report, block the person, community or instance;
  - on your own: edit and delete or erase;
  - for moderators and admins: remove, lock, pin, ban, votes, warn, moderator edit, purge.

## The post page

Two ways in (decided 2026-12-20 and 21):

- **Tapping the words** opens `PostThreadView`: the post read from the top with its comments
  right under it, as on Reddit. The top bar has close, and one bubble with search the
  community, sort comments, "…" and you. The community name shows in the middle once its
  own line has scrolled away.
- **Tapping the picture or video** opens `PostDetailView`: the media big on a page of its own.
  - Swipe sideways for the list's other pictures and videos.
  - Swipe up, or tap the words, to pin the picture to the top third with the post and its
    comments under it. Swipe down on the picture to bring it back.
- Reading a post fresh also marks it read on the instance (`refreshPost`).
- Long text is cut with "Read more". The tab bar is hidden.

## Media

`PostMediaView` decides from `Post.media`:

| Kind | Shown as |
| --- | --- |
| `.image` | The picture, edge to edge on the post page; tap opens `ImageViewer` |
| `.video` | `InlineVideoView`: a still with a play button, downloaded through `VideoStore` when tapped |
| `.link` | A link card with the thumbnail the instance fetched |
| RedGifs link | Plays inline only with the RedGifs switch on, for accounts that show NSFW |

`ImageViewer` gives pinch and double-tap zoom, drag around a zoomed picture, pull down to
close, tap to hide the buttons, and save to Photos. Pictures inside text and comments open it
too (`opensFullScreen`). It is presented from a view with `imageViewer()`. Sheets need their own,
because a sheet that is up covers whatever presents from beneath it.

See [[Networking and privacy|Networking-and-Privacy]] for how pictures and videos are fetched.

## NSFW

The owner's stance: the adult audience must stay fully served, but someone who never joined
an NSFW community should not meet NSFW on the front page. The design is in
[docs/ROADMAP.md](https://github.com/OpenLemmyApp/openlemmy-ios/blob/main/docs/ROADMAP.md) ("NSFW content"); the code is `Models/NSFWPolicy.swift` and
`App/NSFWPrefs.swift`.

- **The account's own switches** live on the instance and apply on the web too:
  - `show_nsfw` off means no NSFW anywhere in the app. The instance leaves it out of lists, and
    the app hides what comes another way, such as a link (`NSFWPolicy.hides`,
    `NSFWHiddenView`). Your own posts stay visible to you.
  - **The app turns `show_nsfw` off, never on.** App Review Guideline 1.2 allows NSFW from a web
    service only when the user turned it on at the service's website. So Settings links to
    `https://<instance>/settings`, sign-up always sends `false`, and restoring a settings backup
    leaves it alone. Don't add a switch.
  - `blur_nsfw` turns blurring on or off.
- **The app's finer choices**, per account and on this phone only (`NSFWPrefs`):
  - whether All, Local and Subscribed show NSFW at all, and from where: *everything* or
    *only communities you joined*;
  - where blurring applies: *everywhere*, *only in lists* (front page, profiles, search,
    saved) or *nowhere*. "Only in lists" leaves pages you opened on purpose, such as a
    community's page or a post, unblurred.
- `FeedPlace` says where a post is shown: `frontPage`, a mixed list, or `chosen` (opened on
  purpose). With `show_nsfw` on, **only the front page leaves anything
  out.** Other places keep the post but may blur it.
- **Guests** (`NSFWPolicy.signedOut`) see no NSFW at all.
- Until an account's follows have loaded, the policy leaves out what *might* not belong and
  blurs everything, rather than show it for a moment.
- The community directory leaves NSFW communities out unless asked for, even for accounts that
  show NSFW, so browsing never opens on adult communities by surprise.

## Read state and history

- Opening a post marks it read on the instance. "Hide read posts" (Settings → Content) keeps
  them out of feeds.
- Settings → History (`HistoryView`) shows upvoted and downvoted posts and comments. Hidden
  and read posts are listed on Lemmy 1.0 only.
