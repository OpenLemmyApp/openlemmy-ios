# Lemmy API coverage

Goal: everything the Lemmy API offers is reachable in OpenLemmy, on both API versions.

Source of the endpoint lists: lemmy-js-client, `release/v0.19` branch (API v3, Lemmy 0.19)
and `main` (API v4, Lemmy 1.0). `main` can be ahead of the released 1.0; endpoints that turn out
unreleased are skipped until a release ships them. Checked on 2026-12-13.

Status: ✅ done · ⬜ to do. "v3 / v4" give the path on each version; "–" means that version has none.

## Done before this plan

Site and my user, login/logout, delete account, post list/get/create/edit/delete, vote, save,
comment list/create/edit/delete/vote/save, follow community, image upload/delete, search
(communities and posts only), person profile/posts/comments, saved lists, edit profile
(name, bio, avatar, banner), report post/comment, block/unblock person and community.

## Phase 1: Inbox and notifications

| Feature | v3 | v4 |
|---|---|---|
| ✅ Replies to me | `user/replies` | `account/notification/list` |
| ✅ Mentions | `user/mention` | `account/notification/list` |
| ✅ Private messages: list | `private_message/list` | `account/notification/list` |
| ✅ Private messages: send, edit, delete | `private_message`, `private_message/delete` | same paths |
| ✅ Report a private message | `private_message/report` | same |
| ✅ Mark one read | `comment/mark_as_read`, `user/mention/mark_as_read`, `private_message/mark_as_read` | `account/notification/mark_as_read` |
| ✅ Mark all read | `user/mark_all_as_read` | `account/notification/mark_as_read/all` |
| ✅ Unread badge | `user/unread_count` | `account/unread_counts` |

## Phase 2: Reading and discovery

| Feature | v3 | v4 |
|---|---|---|
| ✅ Community page (about, rules, mods, stats), join/leave, search inside | `community` | same |
| ✅ Browse all communities (all or this instance; most active, most members, new) | `community/list` | same |
| ✅ Random community (v3: picked from a random page of the list) | `community/list` | `community/random` |
| ✅ Search everything: posts, comments, communities, people, links; addresses and Lemmy links go straight to the thing | `search`, `resolve_object` | `search` |
| ✅ Open any Lemmy link in the app (other links open in the browser) | `resolve_object` | same |
| ✅ Single comment thread, with "show all comments" | `comment`, `comment/list?parent_id` | same |
| ✅ Link preview while writing a post, "use as title" | `post/site_metadata` | same |
| ✅ Hide a post | `post/hide` | same |
| ✅ Mark posts read, hide read posts (setting) | `post/mark_as_read` | + `post/mark_as_read/many` |
| ✅ Upvoted and downvoted history (posts, comments); hidden and read lists on v4 only | `post/list?liked_only` | `account/hidden`, `account/read`, `account/liked` |
| ✅ Browse users (v4 only) | – | `person/list` |
| ✅ Known instances: linked, allowed, blocked (v3 list is cached 10 min; it is ~4 MB) | `federated_instances` | same |
| ✅ Moderation log, site-wide and per community, with filters (v3 pages each kind separately, so paging is approximate) | `modlog` | same |
| ✅ Custom emojis: picker in every editor, shown as `:shortcode:` when reading | in `site` | `custom_emoji/list` |
| ✅ Multi-communities: browse, open as a feed, follow (v4 only) | – | `multi_community/*` |
| ✅ Post tags: shown on posts, filter a community by tag, pick them when writing or editing a post (v4 only) | – | `community/tag` (read side), `tags` in `post` |

## Phase 3: Your account

| Feature | v3 | v4 |
|---|---|---|
| ✅ Sign up: captcha (picture and sound), application answer, invite code (v4), random usernames | `user/register`, `user/get_captcha` | `account/auth/register`, `account/auth/get_captcha` |
| ✅ Verify email: the link in the email opens the instance's website; resend (v4) | `user/verify_email` | + `account/auth/resend_verification_email` |
| ✅ Forgot password: asks for the email, then takes the link from it | `user/password_reset`, `user/password_change` | `account/auth/password_reset`, `…/password_change` |
| ✅ Change password: keeps this device signed in with the new token, every other login ends | `user/change_password` | `account/auth/change_password` |
| ✅ Two-factor (TOTP): set up with a link, QR code or key, turn off (both need a code) | `user/totp/generate`, `user/totp/update` | `account/auth/totp/generate`, `account/auth/totp/edit` |
| ✅ Account settings: NSFW, blur, bots, bot account, languages, email and email notifications, web defaults (feed, sort; comment sort v4); v4 also private messages on/off and hide posts with media | `user/save_user_settings` | `account/settings/save` |
| ✅ Display settings, followed by the app: vote counts (one switch for Lemmy's separate ones; needs 0.19.4), profile pictures, collapsed bot comments; v4 also blocked keywords. Left out: the v4 page size and the web-only look settings; read posts stay the app's own switch under Feeds | `user/save_user_settings` | `account/settings/save` |
| ✅ Export / import settings: to and from a file, choosing the parts, also between v3 and v4; the email address is left out; instances usually allow one of either a day | `user/export_settings`, `user/import_settings` | `account/settings/export`, `…/import` |
| ✅ Signed-in devices: list only, Lemmy can't end a single login; changing the password ends all others | `user/list_logins` | `account/login/list` |
| ✅ My uploads: see and delete them, one at a time (Lemmy 0.19.4 and later); profile picture and banner are marked, v4 also its link previews | `account/list_media` | `account/media/list`, `account/media` |
| ✅ Block an instance: from a post, a community, the instance list; v3 hides its communities and messages, v4 its people too (two requests) | `site/block` | `account/block/instance/*` |
| ✅ Private notes on users: written from the profile menu, marked beside the name in posts and comments | – | `person/note` |
| ✅ Notification settings per post / community; the fuller ones make Lemmy join a community on another instance | – | `post/notifications`, `community/notifications` |
| ✅ Invite links: make, share, delete | – | `account/invite`, `account/invite/list` |
| ✅ OAuth sign-in ("Continue with …"): the service's page in an in-app browser with its own private cookies; the code is taken from the `/oauth/callback` address before it loads; state and PKCE; asks for a username, the application answer or a two-factor code and makes a new trip when the instance wants them | – | `site` (`oauth_providers`), `oauth/authenticate` |

## Phase 4: Running a community (moderators)

| Feature | v3 | v4 |
|---|---|---|
| ✅ Create, edit, delete a community; icon and banner | `community` (POST/PUT), `community/delete` | + `community/icon`, `community/banner` |
| ✅ Add or remove moderators, transfer | `community/mod`, `community/transfer` | same |
| ✅ Ban from community | `community/ban_user` | same |
| ✅ Remove / restore posts and comments | `post/remove`, `comment/remove` | same |
| ✅ Lock post | `post/lock` | same |
| ✅ Lock comment | – | `comment/lock` |
| ✅ Pin post (community / instance) | `post/feature` | same |
| ✅ Distinguish comment | `comment/distinguish` | same |
| ✅ Report queue, resolve reports (posts and comments) | `post/report/list`, `comment/report/list`, `*/resolve`, `user/report_count` | `report/list`, `*/resolve` |
| ✅ Reports about messages and communities (admins) | `private_message/report/*` | `report/list`, `community/report/resolve` |
| ✅ See who voted | `post/like/list`, `comment/like/list` | same |
| ✅ Edit a post as moderator (tags, NSFW), warn | – | `post/mod_edit`, `post/warn`, `comment/warn` |
| ✅ Private communities, approve followers | – | `community/pending_follows/*` |
| ✅ Manage post tags | – | `community/tag` |
| ✅ Report a community | – | `community/report` |

## Phase 5: Running an instance (admins)

| Feature | v3 | v4 |
|---|---|---|
| ✅ Edit instance, icon, banner | `site` (PUT) | + `site/icon`, `site/banner` |
| ✅ Add / remove admins | `admin/add` | same |
| ✅ Ban person, banned list | `user/ban`, `user/banned` | `admin/ban`, `admin/users` |
| ✅ Registration applications | `admin/registration_application/*` | same |
| ✅ Purge person, community, post, comment | `admin/purge/*` | same |
| ✅ Remove / restore a community | `community/remove` | same |
| ✅ Custom emojis | `custom_emoji` | same |
| ✅ Taglines | in `site` (PUT) | `admin/tagline*` |
| ✅ Allow / block instances | in `site` (PUT) | `admin/instance/allow`, `admin/instance/block` |
| ✅ All media on the instance | `admin/list_all_media`, pict-rs delete | `image/list`, `image` (DELETE) |

## Not planned

- `oauth_provider`, first-time setup (`site` POST), `user/leave_admin`: done once on a computer when setting up an instance; the web UI is better for it. Admins step down here through `admin/add`.
- `community/hide` (0.19): replaced in Lemmy 1.0 by removing the community.

- `nodeinfo`, `image/health`: server plumbing with nothing to show.
- `donation_dialog_shown`: only records that the web UI's donation popup was seen.
