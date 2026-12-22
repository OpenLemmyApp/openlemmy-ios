# Inbox and notifications

The Inbox tab holds **replies, mentions and other notifications**. Private messages have their
own tab (see [[Messages]]).

## Where the items come from

- **Lemmy 0.19 (v3):** separate lists for replies, mentions and messages, each with its own
  read call.
- **Lemmy 1.0 (v4):** one notifications list, which also has posts from communities you follow
  for notifications, and moderator actions on your content.
- Both map into `InboxItem` (kit `Models/Inbox.swift`):
  - kinds: `reply`, `mention`, `message`, `subscribed`, `modAction`;
  - content: `comment`, `post`, `message` or `modAction`;
  - a read key (`InboxReadKey`) that tells the client which call marks it read.
- `InboxFilter`: all, replies, mentions, messages, and notifications on 1.0.

## `InboxModel`

`Features/Inbox/InboxModel.swift`:

- Paged, with a generation counter so an older page cannot land in a newer list.
- `setRead` changes the state here first, then on the server, and puts it back if the server
  says no. It returns how many items changed, so the tab badge can drop at once
  (`AppModel.noteRead`). The next refresh corrects it.
- **Mark all read** marks every unread *notification* in the list, not only the loaded pages,
  and **leaves private messages alone**. The server's own "mark all read" would mark messages
  too. It first gathers up to twenty pages, then marks them, because marking while paging
  through "unread only" would move the pages under the cursor.
- A chat opened in the Messages tab marks those messages read; `noteConversationOpened` mirrors
  that here.

## Rows

`InboxRow` gives each kind an icon and a colour, and a sentence in the person's terms. A
moderator action reads, for example, "A moderator removed your post" or "You were made a
moderator" (`ModAction.summary`), not the server's `mod_remove_post`. Tapping opens the comment
thread, the post, or the chat.

## The badge

- `AppModel.refreshUnread()` runs at launch and **every 60 seconds while the app is open**
  (`MainTabView.unreadInterval`). A failed check keeps the last count rather than hiding the
  badge.
- Messages have their own badge, counted from the chats (see [[Messages]]).
- Moderators and admins get counts of reports and join requests in the side menu
  (`moderationCounts`).

## Why there are no push notifications

Lemmy has no push of its own. Push would need a server of ours that holds every user's token,
polls their instance and sends notifications through Apple. That server would see who gets
replies and messages from whom, and the project has no servers on purpose. So the app checks
while it is open. This is a decision, not a gap: see [[Decisions]].

## What reaches your inbox: notification settings

- **Per post** (Lemmy 1.0, `PostNotifications`): all comments, replies and mentions, or none.
- **Per community** (Lemmy 1.0, `CommunityNotifications`): all posts and comments, all posts,
  replies and mentions, or none. Choosing one of the fuller modes also joins the community:
  Lemmy joins a community on another instance by itself when you ask for all its posts.
- **Email notifications** and similar account settings live in Settings → Notifications, saved
  on the instance.
