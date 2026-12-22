# Storage: what the app keeps on the phone

Lemmy keeps your account on the instance. The app keeps as little as it can, and protects
what it has to keep. Everything listed here is on this phone only. None of it is synced,
uploaded or sent to a server of ours (there are none).

| What | Where | Protection |
| --- | --- | --- |
| Account list (host, name, avatar URL, API version) | UserDefaults | App sandbox |
| Login tokens | Keychain, service `me.arifcinartekin.openlemmy.tokens` | `AfterFirstUnlockThisDeviceOnly`, never synced or restored to another device |
| Kept private messages and chat organisation | `ChatArchive`: one `.chats` file per account | AES-GCM with a Keychain key (`WhenUnlockedThisDeviceOnly`), complete file protection, excluded from backups |
| Secret word for hidden chats | Keychain | PBKDF2-SHA256, 200,000 rounds, random salt; only the hash is kept |
| Drafts of posts and replies | `Application Support/Drafts.json` (`DraftStore`) | Complete file protection, excluded from backups |
| Erased comment ids | UserDefaults (`ErasedComments`) | Numbers only |
| App settings (theme, sorts, privacy switches, NSFW choices) | UserDefaults | App sandbox |
| Pictures and videos | Caches folder and the image session's URL cache | Can be cleared in Settings; iOS can clear it too |
| Tor state (guards, directory cache, obfs4 state) | `Application Support/Tor` | Owner-only permissions, not backed up |
| My Town, My Lemming | UserDefaults | App sandbox |

## The message archive (`Messages/ChatArchive.swift`)

The Messages tab keeps a copy of every message so that search can find old ones and the list
opens instantly. The copy is encrypted:

- Each account has its own file. The file name is a **hash of the account id**, not the
  account name, so the folder does not reveal who is signed in.
- The key is 256 random bits in the Keychain with `WhenUnlockedThisDeviceOnly`. It cannot be
  read while the phone is locked, and it never leaves the device.
- The file is AES-GCM sealed, written with complete file protection (iOS encrypts it too
  while locked), and excluded from iCloud and computer backups.
- What it holds: the messages (`StoredMessage`: text, both people, dates, read state and how
  the server marks it read) and the `ChatOrganisation` (pins, stars, mutes, archive, hidden,
  locked, folders).
- **Keep messages on this phone** (Messages settings, on by default). Turning it off drops
  the messages of **every** account on this phone but keeps the organisation
  (`dropMessages(of:)`). The setting and the size shown cover all accounts, so a switch that
  only cleared the active one would have said one thing and done another.
- Signing out deletes the account's file, its key and its secret word. At launch, files and
  keys of accounts that are gone are removed (`removeAll(except:)`).

## Drafts (`Accounts/SavedDrafts.swift`, `Models/Drafts.swift`)

- One draft of a new post per account, plus one per reply target (post, or post and parent
  comment). Edits keep no draft: the text is already on the server.
- A draft is saved while typing, so a crash loses at most a second. It is kept when the sheet
  is swiped away, and thrown away when the post is sent or the user taps "Start over".
- A post draft can hold an uploaded picture. That picture stays on the instance until the
  draft is posted or thrown away, and signing out deletes it from the instance.
- Settings → Drafts lists them all.

## What the instance keeps (and the app cannot change)

To set expectations honestly, the app says this where it matters:

- Deleting a post or comment only hides it. The server keeps the text so it can be restored,
  and other instances keep their copies, marked deleted. "Erase" overwrites the text first.
  See [[Writing]].
- Private messages are stored on the instance in plain text and are readable by its admins.
  Lemmy has no end-to-end encryption.
- Pins, folders, hidden and locked chats exist on this phone only. Other apps and the website
  show every chat.
- Uploaded pictures stay until they are deleted from Settings → Uploads (see
  [[Profile and settings|Profile-and-Settings]]).
