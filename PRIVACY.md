# Privacy Policy

_Last updated: 23 December 2026_

OpenLemmy is a free, open-source iOS app for reading and taking part in
[Lemmy](https://join-lemmy.org), a federated network of communities. This page says
plainly what happens to your information when you use it. The website, openlemmy.com, has its
own section below.

## The short version

- **The app has no server behind it.** There is no OpenLemmy account, and the app sends us
  nothing.
- **The app collects nothing.** No analytics, no tracking, no advertising, no crash-reporting
  SDKs, no third-party SDKs of any kind. The developer receives no data from the app.
- **We are not a data controller for your Lemmy data.** What you post, vote on or send
  goes from your phone straight to the Lemmy instance you chose. That instance's own
  privacy policy applies to it.
- **If you write to us** through the form on our website, we keep what you typed for up to
  90 days, to help you. That is the only information we hold.
- **What stays on your phone stays on your phone.** Settings, drafts, your lemming, your
  saved message archive and your sign-in tokens are kept on the device only.

On the App Store this is declared as **"Data Not Collected"**.

## Who we are

OpenLemmy is developed by an independent developer and published as open source under
the GNU GPL v3.0 at <https://github.com/OpenLemmyApp/openlemmy-ios>. OpenLemmy is not made
by, or affiliated with, the Lemmy project or any Lemmy instance.

## What is kept on your device

| What | Where | Why |
| --- | --- | --- |
| Sign-in tokens for your Lemmy accounts | iOS Keychain | To keep you signed in |
| Your list of accounts and instances | App storage | To switch between accounts |
| App settings (theme, language, privacy options, Tor, swipe actions…) | App storage | To remember your choices |
| Drafts of posts and comments | App storage | So a closed app loses no writing |
| Your private-message archive, chat folders, pins and locks | App storage, encrypted with a key in the Keychain | So you can read and sort your messages, even offline |
| Your lemming and its card settings | App storage | For My Lemming |
| My Town (the town you picked) and its last weather | App storage | For My Town and lemming weather |
| Cached pictures and videos | App cache | To load faster; clear it any time in Settings |

None of this is sent to the developer. Deleting the app deletes it (Keychain items may
remain until iOS removes them; signing out of an account removes its token).

You can export a backup of your settings, follows, saved items and blocks to a file of
your choosing. That file goes only where you put it.

## Who the app talks to

The app connects only to the services below, and only for the reasons given.

1. **The Lemmy instances you use.** Signing in, reading feeds, posting, voting, messaging,
   uploading pictures and every other Lemmy action is a request to your instance (and,
   when you open content from elsewhere, to the instance that hosts it). Instances see
   your IP address unless you use Tor, and store what you post according to their own
   rules. Pictures you upload have their location and camera details removed first.
2. **Hosts of pictures and videos in posts.** Media in Lemmy posts can live on any
   website. Loading it contacts that website. In Settings → Privacy you can choose to load
   pictures from other sites only after a tap.
3. **Open-Meteo** (open-meteo.com), only if you use **My Town** or lemming weather "like
   My Town": the town name you search for, and the town's coordinates rounded to about a
   kilometre, to get the weather. No account, no identifier.
4. **GitHub** (raw.githubusercontent.com), only when you open these documents (Privacy
   Policy, Terms of Use, Acknowledgements) in the app, to read their latest text.
5. **RedGifs**, only if you turn it on in the NSFW settings, to play RedGifs videos.
6. **Imgur**, only to play `.gifv` links that point to Imgur.
7. **The Tor network**, only if you turn on Tor. The app then connects to Tor relays (and,
   if you choose them, bridges such as Snowflake, which use a content delivery network and
   public STUN servers to reach Tor). "Check connection" asks check.torproject.org whether
   your requests come through Tor.
8. **Sign-in providers** your instance offers (OAuth, on Lemmy 1.0), only if you choose to
   sign in with one. This happens in a private in-app browser.

With **Tor turned on, every one of these connections goes through Tor**, and nothing is
sent until Tor is connected.

The app also removes common tracking tags (`utm_…`, `fbclid` and others) from links you
open or post.

## Permissions

- **Photos (add only):** to save a picture or video you choose to Photos. The app never
  asks to read your photo library. When you attach a picture, you pick it with the system
  picker, and the app only sees the picture you picked.
- **Face ID / Touch ID:** only if you turn on the app lock. The check happens in iOS; the
  app never sees your biometric data.

The app does not use your location, contacts, microphone, camera, advertising identifier
or any tracking.

## Website and support

This part is about openlemmy.com, not the app.

- **Reading the site:** no analytics, no tracking and no cookies. The site is hosted by
  Vercel, which processes technical data such as your IP address to deliver the pages and
  keep the service safe.
- **The support form:** we receive only what you type: your message, and your name and email
  address if you give them. We use it to answer you and to fix problems, and for nothing else.
  Please don't send passwords or other people's private information.
- **Where it is kept:** in a database hosted by Neon that only the developer reads. If we
  answer you, the answer goes by email, so a copy stays in our mailbox and yours.
- **How long:** messages are deleted from the database after 90 days, or sooner once they are
  dealt with. The database provider's backups may hold them a little longer.
- **Against spam:** to limit how many messages one sender can send in a day, we keep a
  scrambled code made from the IP address, not the address itself. The code changes every day
  and is deleted after a day.

Your message is handled because you asked us to help you. You can ask for a copy of it or have
it deleted earlier: write through the same form, from the same email address.

## Apple

Apple runs the App Store and may collect information about downloads, and (if you have
turned on "Share With App Developers" in iOS) anonymous crash reports. That is governed by
Apple's privacy policy, not ours. We do not add anything to it.

## Children

OpenLemmy is not directed at children. Lemmy instances set their own age rules, and some
content on Lemmy is for adults only. The app hides NSFW content unless you turned it on for
your account at your instance's website; the app itself can only turn it off.

## Your rights

The app gives us no data about you, so for the app there is nothing for us to give you,
correct or delete. For messages you sent through the website, see "Website and support".
For data held by a Lemmy instance (your posts, comments, messages, profile), contact that
instance's administrators or use its settings; the app also lets you delete your account
on your instance from Settings.

## Changes

If this policy changes, the new text is published in the repository above, and its
history shows every change. The app always shows the current version.

## Contact

Questions about this policy: write to us at <https://openlemmy.com/support>, no account
needed, or open a public discussion at
<https://github.com/OpenLemmyApp/openlemmy-ios/discussions>.
