# Messages

Private messages have **their own tab** (paper plane, next to Home). The Inbox is for
notifications only. The owner wanted a real messaging app feel, along the lines of Instagram
Direct, not Reddit's inbox. The plan is in [docs/ROADMAP.md](https://github.com/OpenLemmyApp/openlemmy-ios/blob/main/docs/ROADMAP.md) ("Messages tab").

A rule that runs through this whole feature: **every setting says plainly what it does and
what it does not**. Pins, folders, hidden and locked chats exist on this phone only, and the
screens say so.

## What Lemmy offers, and what it doesn't

Lemmy messages are between two people. There are **no group chats, voice messages, typing
indicators or reliable read receipts**, and **no end-to-end encryption**: the admins of both
instances can read messages. Pictures and videos are uploaded to your instance and sent as a
link that anyone can open. The Messages settings page has a section that says all of this.

## How chats are built

`Features/Messages/ChatsModel.swift`:

- Messages come from the server as a flat list. `conversations(me:)` groups them by the other
  person into chats.
- `refresh(everything:)` reads the newest page, or with `everything` the whole history (up to
  100 pages). A full download asked for while a short one runs follows right after it.
- `refreshIfStale` re-reads the newest page when it is older than half a minute. The server
  sends each person as they are now, so changed names and pictures show up without a new
  message.
- While the app is open, `MainTabView` checks every 60 seconds for new messages and inbox
  items. **There are no push notifications**: Lemmy has no push of its own, and a relay server
  would see who gets messages from whom.
- If the account changes while a page is on its way, the page is thrown away: it isn't theirs.
- Read state is changed locally first. A message read here but not yet on the server stays read
  when a refresh arrives.
- **Sort order**: pinned chats first, in pin order, then newest first.
- **The unread badge** leaves out hidden, muted and archived chats, so the badge never gives
  a hidden chat away.

## The chat screen

`Features/Inbox/ConversationView.swift`:

- Bubbles, with the oldest at the top. The same message can arrive twice (sent here, then
  loaded), so only the first copy of each is kept.
- The stack is not lazy. Long messages made the lazy stack guess heights wrong, and the bottom
  anchor then landed past the content, showing an empty screen.
- The field sits at the bottom, without the tab bar under it, as in Messages. A message is
  limited to 10,000 characters.
- Each bubble's menu has copy, edit and delete for your own messages, and report for theirs.
  Opening the chat marks their messages read.
- The header capsule shows their picture, name and instance, and opens their profile.
- The paperclip attaches a photo, video, file or the My Lemming card.
- `ConversationRow.preview` shows a message that is only a picture as words, so the list
  never shows an empty line.

## Organising chats (this phone only)

`ChatOrganisation` in `Messages/ChatArchive.swift`, by the other person's id:

| Action | Effect |
| --- | --- |
| **Pin** | On top, in the order pinned |
| **Star** | In the Starred filter |
| **Mute** | Out of the badge |
| **Archive** | Out of All, into Archived |
| **Folders** | User-made; a chip per folder above the list |
| **Lock** | Face ID, Touch ID or the passcode before it opens; taking a lock off needs the same check |
| **Hide** | Out of the list, the badge and search; shows only after the secret word |

The chips above the list are All, Unread, Starred, each folder, and Archived (`ChatFilter`).
Pulling down reveals the search field, as in WhatsApp.

### Hidden chats and the secret word

- The secret word is set in Messages settings. Only a PBKDF2 hash is kept (see [[Storage]]),
  so the word cannot be shown again or recovered, only removed. Removing it brings every hidden
  chat back, because without a word nothing could show them again.
- **Typing the word into search and tapping Search** shows the hidden chats. Anything else
  searches. They go away again when the app goes to the background (`appLeft`).
- New messages in hidden chats still arrive, without a badge.
- When the last hidden chat is unhidden, the Hidden list closes, since it would show nothing.
- They are hidden in this app on this phone only: not on the website, not in other apps, and
  not from the instance's admins. The settings text says exactly this.

### Locks

- **Lock the Messages tab** asks for authentication before the tab shows anything, each time
  the app comes back.
- **Lock a single chat** from its menu.
- On a phone with no passcode nothing can be locked, and the settings say so.
- This locks the app on this phone only. The same messages can be read on the website or in
  another app.

## Keeping messages on the phone

On by default. Kept messages let search find old ones and show the chats before the server
answers. They are encrypted, excluded from backups (so they download again after a restore),
and stored per account. Details are on [[Storage]].

- **Turned off**, only what is on screen is kept, in memory. Turning it off deletes the kept
  messages of *every* account on this phone; pins, folders, hidden and locked chats stay.
- **Delete downloaded messages** removes the copy on this phone. The messages stay on the
  server and download again.
- **Clear pictures and videos** empties the cache of the whole app, not only Messages, and the
  text says so.

## Starting a chat

`NewChatView` (pencil button): people you already chat with, or anyone found by name or
address (`PersonSearch` understands `name`, `@name@host` and `u/name@host`). A profile's
message button opens the chat too.
