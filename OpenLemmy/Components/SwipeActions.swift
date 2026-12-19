import SwiftUI
import OpenLemmyKit

/// App settings kept on this device (not on the Lemmy account).
enum AppSettingsKey {
    /// Swipe a post or comment to vote, save, hide or reply. On by default.
    static let swipeActions = "app.swipeActions"
}

extension View {
    /// Swipe right to vote, left to save or hide, as in other Lemmy and Reddit apps.
    /// A full swipe right upvotes; a full swipe left saves.
    func postSwipeActions(
        _ post: Post,
        onVote: @escaping (Vote) -> Void,
        onSave: @escaping () -> Void,
        onHide: (() -> Void)?
    ) -> some View {
        modifier(PostSwipes(post: post, onVote: onVote, onSave: onSave, onHide: onHide))
    }

    /// Swipe right to vote, left to reply or save. A full swipe right upvotes; a full swipe
    /// left replies.
    func commentSwipeActions(
        _ comment: Comment,
        canReply: Bool,
        onVote: @escaping (Vote) -> Void,
        onReply: @escaping () -> Void,
        onSave: @escaping () -> Void
    ) -> some View {
        modifier(CommentSwipes(comment: comment, canReply: canReply, onVote: onVote, onReply: onReply, onSave: onSave))
    }
}

private struct PostSwipes: ViewModifier {
    let post: Post
    let onVote: (Vote) -> Void
    let onSave: () -> Void
    let onHide: (() -> Void)?
    @AppStorage(AppSettingsKey.swipeActions) private var enabled = true

    func body(content: Content) -> some View {
        if enabled {
            content
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    VoteSwipeButtons(myVote: post.myVote, onVote: onVote)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(post.isSaved ? "Unsave" : "Save",
                           systemImage: post.isSaved ? "bookmark.slash.fill" : "bookmark.fill", action: onSave)
                        .tint(.green)
                    if let onHide {
                        Button("Hide", systemImage: "eye.slash.fill", action: onHide)
                            .tint(.gray)
                    }
                }
        } else {
            content
        }
    }
}

private struct CommentSwipes: ViewModifier {
    let comment: Comment
    let canReply: Bool
    let onVote: (Vote) -> Void
    let onReply: () -> Void
    let onSave: () -> Void
    @AppStorage(AppSettingsKey.swipeActions) private var enabled = true

    func body(content: Content) -> some View {
        if enabled, !comment.isDeleted, !comment.isRemoved {
            content
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    VoteSwipeButtons(myVote: comment.myVote, onVote: onVote)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    if canReply {
                        Button("Reply", systemImage: "arrowshape.turn.up.left.fill", action: onReply)
                            .tint(.blue)
                    }
                    Button(comment.isSaved ? "Unsave" : "Save",
                           systemImage: comment.isSaved ? "bookmark.slash.fill" : "bookmark.fill", action: onSave)
                        .tint(.green)
                }
        } else {
            content
        }
    }
}

/// Upvote first (the full swipe), then downvote. Swiping again on the same vote takes it back.
private struct VoteSwipeButtons: View {
    let myVote: Vote
    let onVote: (Vote) -> Void

    var body: some View {
        Button(myVote == .up ? "Remove upvote" : "Upvote", systemImage: "arrow.up") { onVote(.up) }
            .tint(.orange)
        Button(myVote == .down ? "Remove downvote" : "Downvote", systemImage: "arrow.down") { onVote(.down) }
            .tint(.indigo)
    }
}
