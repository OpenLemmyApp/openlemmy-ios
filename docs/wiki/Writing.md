# Writing

## The editor

`Features/Compose/MarkdownEditor.swift` is a plain text editor with a row of tools above it:

- a paperclip (attach a photo, video or file);
- spoiler;
- the instance's custom emojis (`EmojiPicker`, by category, with a filter);
- an eye that previews the Markdown.

There is deliberately **no `selection:` binding**: with it, iOS 26 dropped letters when typing
fast ("one two three four five" arrived as "one two thr"). So the tools add their text at the
end, with pictures and spoilers on a line of their own, instead of at the cursor.

## Post composer

`Features/Compose/PostComposer.swift` creates a post or edits one of your own.

- **Community picker** (`CommunityPicker`): followed communities first, or a search of every
  community the instance knows. The search is debounced.
- **Title** is one line (Lemmy titles cannot hold line breaks; `keepsOneLine`). There is
  also a **link**, a **body**, **NSFW** and **tags** (Lemmy 1.0).
- **Link preview.** After typing pauses, the *instance* is asked what the link is (title,
  description, picture). The phone never fetches the page itself.
- **Tracking parameters** come off the link before posting when "Clean links" is on.
- **Media.** The first upload, while there is no link yet, becomes the post's own picture or
  video (`takeAsPostMedia`). Later uploads go into the body.
- **Tags** are sent only if they loaded and, when editing, actually changed. A failed load must
  not take the post's tags off.
- **Uploads that will not be posted** (removed, replaced, or left by closing the composer) are
  deleted from the instance again. This is best effort: if the delete fails, the picture stays,
  as it would with Lemmy's own web interface.

## Comment composer

`Features/Compose/CommentComposer.swift` covers a reply to a post, a reply to a comment, and
editing a comment. The text being answered is shown above the editor, plain and with spoilers
closed. The raw text would give away what they hide.

## Drafts

- A new post and every reply are kept as drafts **while typing**, so a crash or a closed app
  loses at most a second. Swiping the sheet away keeps the draft.
- Edits keep no draft. The comment or post is on the server, and a draft of an edit would be
  confusing.
- Coming back shows "Draft restored" (`DraftRestoredNote`) with **Start over**, which throws
  the draft away together with its uploaded picture.
- Settings → Drafts (`DraftsView`) lists every draft of the account.
- Storage and protection are described on [[Storage]].

## Uploads and metadata

`Components/Attachments.swift` (`AttachmentUpload`) is the one way to upload, so the same
privacy rules apply everywhere:

- **Photos are redrawn** from their pixels by `ImagePreparation` (kit). No EXIF, GPS, camera
  serial or capture time is copied. The orientation is applied to the pixels, since the tag
  is dropped. Large photos are scaled to 2560 px on the longest side. Transparent images stay
  PNG; everything else becomes JPEG.
- **GIFs** are uploaded as they are. Redrawing would lose the animation, and GIFs carry no
  location data.
- **Videos** are copied to a new MP4 without location, device or date details
  (`withoutMetadata`). Picture and sound are passed through, not re-encoded. Only a file
  already on the phone is accepted, because a web address would be fetched around Tor.
- Uploads go only to the account's own instance. Settings → Uploads lists them and can delete
  them (see [[Profile and settings|Profile-and-Settings]]).
- In chats the paperclip also offers the My Lemming card (see
  [[News, My Town and My Lemming|News-Town-Lemming]]).

## Deleting and erasing

Lemmy's delete **only hides**. The server keeps the text so its author can restore it, and
other instances keep their copies, marked deleted. Only admins can purge. So the app offers
two choices (`Components/DeleteChoices.swift`):

- **Delete**: Lemmy's normal delete.
- **Delete and erase** (`Models/Erasing.swift`): first overwrite the title, text and link with
  `[deleted]`, then delete. The edit federates like any other edit, so other instances get the
  overwritten text too. A title needs at least three characters, which is why the placeholder
  is `[deleted]` and not empty. Lemmy lets authors edit their deleted posts, so the erase also
  makes sure the post stays deleted.
- With **Always erase** on (Settings → Privacy), Delete always erases.

**Recently deleted** (`Features/Profile/DeletedContentView.swift`):

- Lemmy has no list of deleted items, so this screen reads your profile page by page and keeps
  the deleted ones.
- Each item can be **restored** or **erased**.
- Things removed by moderators are shown apart and only inform: a removal is not yours to undo.
- Lemmy never sends a deleted comment's text, not even to its author, so the app cannot tell an
  erased comment from one that was only deleted. `ErasedComments` remembers the ids this device
  erased, as numbers only, dropped on sign-out. A comment erased from another app still looks
  "only deleted"; erasing it again does no harm.
