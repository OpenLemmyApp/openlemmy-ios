# Administration

Admins of an instance get an **Admin** entry in the side menu (`Features/Admin/AdminView.swift`)
with everything needed to run the instance from a phone. Endpoint status is in
[docs/API_COVERAGE.md](https://github.com/OpenLemmyApp/openlemmy-ios/blob/main/docs/API_COVERAGE.md) (phase 5).

| Page | What it does |
| --- | --- |
| **Applications** (`ApplicationsView`) | Sign-up applications for instances that ask new people a question. Approve, or deny with a reason that is emailed to them |
| **Reports** (`AdminReportsView`) | Reports only admins see: private messages, and on 1.0 whole communities. The reported text comes first, because admins judge what was sent. Removing or restoring a community settles its reports |
| **Banned people** (`BannedPeopleView`) | Lift an instance ban early. On 1.0 only the instance's own users are listed |
| **Site settings** (`SiteSettingsView`) | Name, descriptions, icon, banner, sign-up mode (open, application, invite, closed) and the application question. Rate limits, federation details and languages stay in Lemmy's web interface |
| **Taglines** (`TaglinesView`) | Short lines the web front page shows at random |
| **Custom emojis** (`CustomEmojisView`) | Add, change and delete. An image uploaded in the sheet and not saved is deleted again. Lemmy 0.19 cannot rename an emoji |
| **Federation** (`InstanceFederationView`) | Block an instance for everybody, or keep an allow list. Adding the first allowed instance turns the allow list on, and the sheet says so |
| **Admins** (`AdminsView`) | List; remove an admin. Making someone an admin is on their profile, for people with an account on this instance only |
| **All media** (`InstanceMediaView`) | Every image uploaded to the instance, to find and delete what must not stay |

## Actions on content and people

From the "…" menus, for admins (`AdminRowSheet`, `InstanceSheets.swift`):

- **Ban from the instance** (`InstanceBanSheet`), for a while or for good on 1.0 (0.19 bans
  last until lifted), optionally removing what the person wrote.
- **Purge** (`PurgeSheet`) a post, comment, person or community. It deletes from the database
  for good. Removing is the usual tool; purge is for what must not stay at all, such as illegal
  content. The sheet says what goes with it. A purged post drops out of the lists, which is the
  closest the app has to "gone".
- **Remove or restore a community** (`RemoveCommunitySheet`). Unlike a purge, this keeps
  everything, so it can be taken back.
- **Pin a post to the whole instance.**

## Testing

Admin tools were checked on the local test servers only, with the `admin` account, never on a
real instance. See [[Testing]] and `scripts/testserver/README.md`. Known differences found
there:

- Lemmy 1.0-beta.3 has no separate counts for message and community reports, so no admin
  badge shows on 1.0.
- On 1.0, site settings take about a second to apply, because Lemmy caches them.
