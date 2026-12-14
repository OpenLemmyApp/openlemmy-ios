import Foundation

/// Lemmy's delete only hides a post or comment: the server keeps the text so its author
/// can restore it, and other instances keep their copies marked deleted. Users cannot
/// purge their own content (only admins can). The closest a user can come is to overwrite
/// the text first; the edit reaches other instances like any other edit.
public enum Erased {
    /// What replaces an erased title or comment. Lemmy needs a title of 3+ characters.
    public static let placeholder = "[deleted]"
}

extension Post {
    /// True once the title, text and link have been overwritten.
    public var isErased: Bool {
        title == Erased.placeholder && (body ?? "").isEmpty && url == nil
    }
}

extension Comment {
    public var isErased: Bool { content == Erased.placeholder }
}

extension LemmyClient {
    /// Overwrites the post's title, text and link, and makes sure it stays deleted.
    /// Lemmy lets authors edit their deleted posts, so it never shows up again meanwhile.
    public func erasePost(_ post: Post) async throws -> Post {
        let draft = PostDraft(
            communityID: post.community.id, title: Erased.placeholder,
            url: nil, body: nil, isNSFW: post.isNSFW, altText: nil
        )
        let edited = try await editPost(id: post.id, draft)
        return edited.isDeleted ? edited : try await deletePost(id: post.id, true)
    }

    /// Overwrites the comment's text, and makes sure it stays deleted.
    public func eraseComment(_ comment: Comment) async throws -> Comment {
        let edited = try await editComment(id: comment.id, content: Erased.placeholder)
        return edited.isDeleted ? edited : try await deleteComment(id: comment.id, true)
    }
}
