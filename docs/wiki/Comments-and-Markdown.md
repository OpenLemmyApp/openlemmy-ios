# Comments and Markdown

## Loading comments

`Features/Post/PostDetailView.swift` → `PostDetailModel`:

- Lemmy sends comments as a **flat list**, each with a `path` such as `0.12.57.103`.
  `CommentTree.build` (kit) nests them by path and keeps the server's order among siblings.
  A comment whose parent is missing becomes a root, so nothing is dropped.
- Lemmy caps the first request at 300 comments and a maximum depth. `CommentNode` keeps
  `hiddenReplyCount` and `ownHiddenReplyCount`. Lemmy's `child_count` counts *every*
  descendant, so without the second number a parent would keep offering "more replies" that
  are really missing further down. `loadReplies(to:)` fetches them. A comment whose request
  brought nothing new is marked exhausted, and its button goes away.
- `CommentTree.flatten` turns the tree into a list for SwiftUI and skips collapsed branches.
- **Bot comments** start collapsed when the account hides bots. Opening one keeps it open.
- **Focus.** A comment opened from a link, search, a profile or the inbox shows only its thread:
  the parent for context, the comment, and its replies. "Show all comments" leaves the thread.
- Sort: Hot, Top, New, Old or Controversial. The default is in Settings → App.

## Where comments show

- On the post page (`PostThreadView`) right under the post.
- In the **comments sheet** (`commentsSheet()`), which the comment button opens from a feed
  without opening the post. It starts at half the screen and can be pulled up to full height.
  Pulling down at the top moves the sheet, so pull to refresh is off inside sheets
  (`refreshableOutsideSheets`). Profiles and communities opened from a comment open inside the
  sheet, above the post.
- Outside their posts, on profiles and in saved comments (`CommentPageModel`,
  `ProfileCommentRow`).

## The comment row

`CommentRow` in `PostDetailView.swift`:

- Thread lines are coloured by depth (`Color.threadColor`).
- Picture and name are one tap target, big enough for a thumb.
- The action row has vote, reply, save and a "…" menu: copy, share, report, block; edit and
  delete on your own comments; for moderators, remove, ban, lock replies (1.0), distinguish
  your own comment as a moderator's, votes and warn.
- **Swipe actions**: right to vote, left to reply or save (a full swipe left replies).
- A comment removed by a moderator still shows its text to moderators, because the instance
  sends it to them.
- Moderators can still answer under a locked comment.
- The question for a destructive action is asked from the row, not the list. On iOS 26 the
  question then opens beside the view that asked.

## Markdown

Lemmy uses CommonMark plus a few extras. SwiftUI's `Text` understands only *inline* Markdown
(bold, italics, links, code spans), so `Markdown/Markdown.swift` in the kit first splits the
text into blocks, and `Components/MarkdownView.swift` lays each block out:

| Block | Notes |
| --- | --- |
| Paragraph, heading, rule | Inline Markdown inside goes to `Text` |
| Quote | Nested blocks |
| List | Ordered (with start number) or not; indented lines continue the item |
| Code | Fenced with ``` or ~~~; monospaced and scrollable sideways |
| Spoiler | Lemmy's `::: spoiler Title` … `:::`; closed until tapped |
| Image | A picture on its own line becomes a full-width image that opens `ImageViewer` |

- **Inline images** become links to the picture, because `Text` cannot show them.
- **Custom emojis**, written by Lemmy's web app as `![alt](url "emoji shortcode")`, read as
  their `:shortcode:`. Shown full width, they would drown the sentence they sit in.
- **Previews.** `markdownPreview` gives one line of plain text with no headings, quotes, list
  marks, links or emphasis. `Markdown.hidingSpoilers` reduces each spoiler to its title, and
  `removingImages` drops pictures. The chat list, the inbox and the quote of a comment you
  are replying to all use these, so a preview never gives away what a spoiler hides.
- **Links** go through `SafeLinks`. Lemmy's own links (`/c/name@host`, `/u/name`) open
  inside the app. See [[Networking and privacy|Networking-and-Privacy]].
- Text that is the user's own, such as a bio, a note or a blocked keyword, is shown
  **verbatim**, so `@` addresses are not turned into email links.
