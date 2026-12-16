import Foundation

/// What a post puts in your inbox. Lemmy 1.0 and later.
public enum PostNotifications: String, Sendable, Hashable, CaseIterable, Codable {
    case allComments = "all_comments"
    case repliesAndMentions = "replies_and_mentions"
    case mute
}

/// What a community puts in your inbox. Lemmy 1.0 and later.
public enum CommunityNotifications: String, Sendable, Hashable, CaseIterable, Codable {
    case allPostsAndComments = "all_posts_and_comments"
    case allPosts = "all_posts"
    case repliesAndMentions = "replies_and_mentions"
    case mute

    /// Posts of a community on another instance only arrive while you are a member, so
    /// Lemmy joins it for you when you choose one of these.
    public var joinsRemoteCommunity: Bool { self == .allPostsAndComments || self == .allPosts }
}

extension PostNotifications {
    /// As with `CommunityNotifications.joinsRemoteCommunity`.
    public var joinsRemoteCommunity: Bool { self == .allComments }
}
