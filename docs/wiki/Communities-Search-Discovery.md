# Communities, search and discovery

## Community page

`Features/Home/CommunityView.swift` (layout decided 2026-12-13):

- **Banner** with glass buttons floating over it: back on the left; on the right one bubble with
  search in this community, "+" to post here, share, and "…" for the rest.
- Icon, name and `name@host` (verbatim, so the address is not turned into an email link), a
  **Join** button, and the summary.
- **Posts | About** tabs (`UnderlineTabBar`). About shows the rules, numbers and moderators
  (`CommunityAbout`).
- The "…" menu has:
  - block the community or its whole instance;
  - notifications (1.0);
  - message a moderator: Lemmy has no shared moderator inbox, so a message goes to one
    moderator;
  - report the community to its admins (1.0);
  - modlog;
  - for moderators: manage community.
- **Join states**: not joined, joined, or pending. A community on another instance can stay
  "pending" until that instance answers, so the app asks the server instead of guessing.
- **Blocking a community also leaves it** (Lemmy does this), so the page shows the new member
  count and the Join button. If a block of the whole instance hides the community, the page
  says so and offers to undo it.
- **Tags** (1.0): `TagFilterBar` above the posts shows all posts or only those with one tag.

## Joining and the side menu

`AppModel.follow` joins or leaves and keeps the side menu's list in step. Lemmy makes you a
moderator *and* member of a community you create, and the menu shows that too.

## Explore

`ExploreCommunitiesView`: every community the instance knows, sorted by most active, most
members or new, with join buttons. NSFW communities stay out unless asked for (see
[[Feeds and posts|Feeds-and-Posts]] → NSFW).

## Search

`Features/Home/SearchView.swift`:

- Searches posts, comments, communities and people **across everything the instance knows**.
  Tabs: All, Posts, Comments, Communities, People, Links, Media.
- **An address or Lemmy link is looked up first** (`LemmyClient.resolve`). Pasting
  `https://other.instance/post/123` shows that post, fetched through your own instance, so you
  can vote and reply.
- Communities and people searches rank exact names first and look up addresses on other
  instances (`CommunitySearch`, `PersonSearch` in the kit).
- **Media** shows picture and video posts as a grid of squares, three to a list row. One grid
  in a single row had to be measured again, all of it, each time a page arrived, and scrolling
  stuck there. Pictures and videos are picked out of ordinary post pages, so one page can hold
  few. The app asks for the largest page Lemmy gives, which takes the server about as long as a
  small one (measured on lemmy.world, December 2026).
- A post opened from Posts results opens on a page that moves on through the other results.
- Search can be limited to one community (`communitySearch`) or one person (`personSearch`).
- Debounced, with each search keyed by its query, so stale results are never shown for a new
  query.
- The search field is drawn by hand. The system one lives in the navigation bar, and that bar
  stayed on screen over profiles opened from search, which draw their own back button: two back
  buttons.

## Lemmy links in content

`LemmyLinkView` opens a link to a post, comment, community, person or multi-community, on this
instance or another. Ids in a link belong to the instance in the link and can be used as they
are only when that is your instance; otherwise the object is resolved through your instance.
Links that turn out not to be Lemmy go to the browser (see
[[Networking and privacy|Networking-and-Privacy]]).

## Directories (Lemmy 1.0)

`Features/Discovery/DirectoryViews.swift`, all on `PagedListModel`:

- **People**: everyone the instance knows; top posters, top commenters, newest, oldest.
- **Instances**: those this one talks to, allows or blocks, with your own block button. On
  the Blocked list, your instance has already cut them off, so blocking again does nothing.
- **Multi-communities**: feeds made of several communities. `MultiCommunityView` shows who
  made one, its communities and their posts in one feed, with Follow.

## Modlog

`ModlogView`: what moderators and admins did, for one community or the whole instance. Lemmy
keeps this public so moderation can be checked. There are filters by kind. Removed items still
open for moderators and the author; purged ones are gone.

## Blocking

`Features/Safety/BlockedView.swift` and `AppModel`:

- **People, communities and instances.** Every list hides blocked content **at once**, through
  `MyUser.hides(_:)`, without waiting for a reload.
- Blocking an instance on 1.0 can cover its communities, its people, or both. On 0.19 it covers
  only communities. The app does not offer to block your own instance (Lemmy refuses) or one
  that is already blocked.
- An instance block can take two requests. If one fails half way, the app reads what is blocked
  now instead of guessing.
- Blocks made on the website or in another app show up too.
- **Keyword blocks** (1.0, `BlockedKeywordsView`): words that keep a post out of your feeds.
  Each save sends the whole list, so saves go one after another.

## Reporting

`ReportSheet`: posts, comments, messages, and on 1.0 whole communities (to admins). The reason
is chosen from a list. **The reason is sent in English**, so every moderator can read it,
followed by the user's own words (up to 500 characters). A community is not measured against
its own rules, so that reason is not offered for one.
