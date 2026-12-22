# Moderation

The app has every moderator tool the Lemmy API offers, on both versions where the version has
it. The owner asked for this from the start, because moderators are the people most likely to
leave a client that cannot do their job. Endpoint status is in
[docs/API_COVERAGE.md](https://github.com/OpenLemmyApp/openlemmy-ios/blob/main/docs/API_COVERAGE.md) (phase 4).

## Who sees moderator tools

`AppModel.canModerate(_:)` is true when you moderate the community (from `MyUser`) or are an
admin of the instance. Menus on posts, comments and community pages add moderator entries only
then.

## On posts and comments

`Features/Moderation/ModerationSheets.swift`, `MoreModeration.swift` and `ReportsView.swift`:

| Action | Notes |
| --- | --- |
| **Remove / restore** (`RemoveSheet`) | With a reason, up to 1,000 characters, which goes into the public modlog. Removing something also settles the reports about it |
| **Lock / unlock** a post | Nobody can comment |
| **Lock a comment's replies** (1.0) | Locks every reply under it too, on the instance and in the app. Moderators can still answer |
| **Pin** to the community or, for admins, to the instance | |
| **Distinguish** your own comment as a moderator's | |
| **Ban from the community** (`BanSheet`) | 1 day, 3 days, 1 week, 1 month, until a date, or without an end; "remove what they wrote" (1.0 also removes their votes, so scores drop to 0) |
| **Votes** (`VotesSheet`) | Who voted; moderators and admins only |
| **Warn** (1.0, `WarnSheet`) | Sends the author a warning without removing anything |
| **Moderator edit** (1.0, `ModeratorEditSheet`) | Changes another person's post tags and NSFW mark |

The sheets are presented by the list, not the row (`rowSheets()`), and every list showing the
post or comment updates at once through `HomeModel`.

## Reports

`ReportsView`: what people reported, in one community or in all you moderate. You can filter
by unresolved, and open, remove, restore, ban or resolve from each report. Resolved reports stay
in the list, so a mistake can be taken back. The side menu shows a count
(`AppModel.refreshReportCount`).

## Running a community

`ManageCommunityView`:

- **Edit the community** (`CommunityEditor`): title, description, icon, banner, NSFW, who can
  post, and visibility on 1.0. Pictures are saved right away; the text is saved with Save.
  Visibility options, each described in plain words:
  - Everybody;
  - Unlisted: readable with the link, kept out of lists and feeds;
  - This instance only;
  - Signed-in people here;
  - Approved people (private, with join requests).
- **Moderators** (`ModeratorsView`): Lemmy ranks moderators by how long they have been
  moderators, and each one can only act on those below. You can add a moderator
  (`PersonPicker`), remove one, stop moderating, or **make someone the top moderator**. The
  last one cannot be undone by yourself, and the question says so.
- Only the top moderator and admins decide about the community itself, such as deleting it.
- **Post tags** (1.0, `PostTagsView`): make, change and delete tags, with Lemmy's ten colours.
- **Join requests** (1.0, `JoinRequestsView`): people asking to join private communities you
  moderate; approve or deny.
- **Modlog** of the community.
- **Create a community**: "+" in the side menu (`CommunityEditor` without a community). Lemmy
  makes you its moderator and member.

## Testing moderator tools

Real instances cannot be used for this. The local test servers have a seeded `testmod`
account, moderator of `c/modtest`, with reports on a post, a comment and a message (and on 1.0
a community). The owner's own community `c/openlemmyapp@lemmy.world` was allowed for posts
clearly marked as tests. See [[Testing]].
