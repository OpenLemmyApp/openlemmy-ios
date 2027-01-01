# Profile and settings

## The You tab

`Features/Profile/YouView.swift` shows **your own profile**, as on Instagram, X or Reddit. It
is not a list of account controls (decided 2026-12-13).

- **Top left**: a small glass button with a person symbol. It opens the accounts sheet:
  switch, add, sign out. **Holding the You tab** does the same from anywhere: slide up to an
  account and let go (`AccountSwitcher`).
- **Top right**: one glass bubble with search, "+", share, and a **gear** that opens the
  settings menu (`SettingsMenu`).
- The tab bar shows your picture, round, ringed when the tab is selected, or your initial on a
  colour (`TabAvatar`).
- Guests see an explanation and a way to make an account (`GuestYouView`).

## Profiles

`ProfileView` is used for your own profile and for others (`PersonProfileView`):

- Banner, picture, display name, bio, then numbers: posts, comments, account age and
  moderated communities. Lemmy has no karma.
- A thin ring goes round the picture **only** when its edge would melt into the banner or the
  page (`EdgeContrast` compares the rim of the picture with the banner corner and the page
  colour, once per picture and theme).
- Tabs: Posts, Comments, About. Comments load on first view of their tab.
- Your own deleted posts and comments are left out, as Lemmy's counts leave them out.
- On someone else's profile: message, share, search what they wrote, block the person or
  their instance, report, a **private note** (Lemmy 1.0, `PersonNoteEditor`; a small mark
  beside their name shows that you have one), and for admins ban, purge and make admin.
- **Edit profile** (`EditProfileView`): display name, bio, picture and banner. A plain-colour
  picture or banner can be made in the app (`ColourImageSheet`). Pictures are prepared like
  every upload, with metadata stripped (see [[Writing]]). The tab bar, side menu and account
  list show a new picture at once.

## The settings menu (gear)

| Group | Entries |
| --- | --- |
| Your stuff | Saved, Activity (history), Recently deleted, Drafts, My uploads, Edit profile |
| Settings | Content, Account, Notifications, Privacy, Tor, App |
| About | About OpenLemmy (version, licences, privacy policy, terms, acknowledgements) |
| Feedback | Report a bug, Ideas and questions, then the GitHub mark |

### Settings pages

`Features/Account/AccountPreferencesView.swift`. Each page mixes **settings saved on the
instance** (they apply on the web too) with **the app's own choices kept on this phone**, and
says which is which.

- **Content**:
  - Feeds: open on, post sort, comment sort, hide read posts (phone).
  - NSFW: hide all (instance; turning it on is done on the instance's website); home feed and its scope (phone); blur scope (instance blur plus
    phone "only in lists"); RedGifs (phone). See [[Feeds and posts|Feeds-and-Posts]].
  - Filters: bots, posts with images or video, languages, blocked keywords (1.0).
  - Display: vote counts, profile pictures, collapse bot comments, play GIFs (instance).
  - Blocked people, communities and instances.
- **Account**: email (an instance that checks addresses keeps the old one until the link is
  opened, so the screen shows what the instance really has), allow private messages, bot
  account, defaults on the web, Security (password, two-factor, signed-in devices), invites
  (1.0), backup, delete account.
- **Notifications**: email me replies and messages.
- **Privacy** (phone): always erase, app lock, hide in app switcher, remove tracking from
  links, load pictures from other sites, clear kept pictures and videos. See
  [[Networking and privacy|Networking-and-Privacy]].
- **Tor**: see [[Tor]].
- **App** (phone): theme, accent colour, app icon, open links in the app, swipe actions. The
  app's language is chosen in iOS Settings → OpenLemmy → Language (see [[Localization]]).

`AccountPreferencesModel.change` shows a change at once and sends only that change. If the
instance refuses, it reads everything again, so the screen shows what is really saved.

## Settings backup

`SettingsBackupView` and kit `Models/SettingsBackup.swift` use Lemmy's own export file: profile,
settings, followed communities, saved items and blocks.

- The file holds no password. **The email address Lemmy puts in is taken out**, since restoring
  never uses it.
- A backup made in this session is held in memory (`AppModel.holdBackup`). Instances often allow
  one export a day, and closing the save sheet would otherwise cost the day's only try.
- **Restore** shows what is inside and lets the user pick parts: profile, settings, communities,
  saved, blocked. **Only an allowlist of fields is sent.** A file that Lemmy did not make is
  refused. One bad address makes the instance refuse the whole file, so bad addresses are left
  out. Lemmy takes at most 10,000 addresses but checks only after changing the profile, so the
  app checks first.

## My uploads

`UploadsView` lists every picture the account has on its instance, with a way to delete it.

- The app marks uses it can know: profile picture, banner, link preview. Posts and comments
  cannot be looked up, so the delete warning says that they will show a broken picture and
  that copies other instances saved can remain.
- The answer to a delete can get lost after the instance has done it, so the app looks again
  before complaining.

## App icons

`AppIconPicker`: Default, Night, Purple, Green, Orange, Pink; Rainbow, Progress Pride, Trans;
Wink, Sleepy, Bumped, Terminal, Amber. The names match
`ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES` in `project.yml` and the files in
`Resources/AlternateIcons`. All of them are made by `design/make_icon.py` (see
[[Building and releasing|Building-and-Releasing]]). The app-switcher cover shows the lemming of
the chosen icon. The current choice is marked with a ring rather than a tick, because the
accent may be white.

## About

`AboutView` shows the version, the licence, credits, a link to join-lemmy.org, and **bundled licences**
(`Resources/Licenses`): Tor, OpenSSL, libevent, and lyrebird with Go and the modules linked
with it (`bridges.txt`, written by `build-bridges.sh`). Their licences require shipping these texts. The privacy policy, terms and
acknowledgements are read from the repository (`ProjectDocuments`), so they are never built
into the app and can change without an update.

## Feedback

Below About, **Report a bug** opens GitHub's bug form (`.github/ISSUE_TEMPLATE/bug_report.yml`)
and **Ideas and questions** opens the repository's Discussions. `AppLinks.bugReport` fills in
only the app version, build and iOS version through the form's field ids (`app-version`,
`ios-version`); nothing about the user or their accounts goes into the link. Both open in the
browser through `browserLinks`, so with Tor on the app asks first, as for any link that leaves
Lemmy. The footer reminds that GitHub is public. If a field id in the form changes, change it in
`AppLinks` too, or the prefill silently stops.
