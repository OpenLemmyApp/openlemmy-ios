import Foundation

/// Which NSFW posts the All and Local feeds show. Kept on the device, per account: Lemmy
/// itself only knows "show" and "hide" for the whole account.
public enum NSFWFeedMode: String, CaseIterable, Codable, Sendable {
    /// None anywhere, as if the account hid NSFW, without changing the account.
    case hide
    /// In All and Local, only from communities you joined. The default.
    case joinedOnly
    /// Everything the instance sends.
    case show
}

/// Where a list of posts is shown, for `NSFWPolicy`.
public enum FeedPlace: Sendable {
    /// All, Local or Subscribed on the front page.
    case frontPage
    /// One community's page or a multi-community's feed, which you opened on purpose.
    case chosen
}

/// What the app does with NSFW posts: the account's own switches plus the app's finer ones.
public struct NSFWPolicy: Hashable, Sendable {
    /// The account's `show_nsfw`. When off the instance sends no NSFW posts at all.
    public var accountShowsNSFW: Bool
    public var feedMode: NSFWFeedMode
    /// The account's `blur_nsfw`.
    public var blur: Bool
    /// Leaves media unblurred in communities you joined.
    public var clearInJoined: Bool
    public var joinedCommunityIDs: Set<Int>

    public init(
        accountShowsNSFW: Bool, feedMode: NSFWFeedMode = .joinedOnly, blur: Bool = true,
        clearInJoined: Bool = false, joinedCommunityIDs: Set<Int> = []
    ) {
        self.accountShowsNSFW = accountShowsNSFW
        self.feedMode = feedMode
        self.blur = blur
        self.clearInJoined = clearInJoined
        self.joinedCommunityIDs = joinedCommunityIDs
    }

    /// Leaves nothing out and blurs everything: for guests and before the account loads.
    public static let signedOut = NSFWPolicy(accountShowsNSFW: true, feedMode: .show, blur: true)

    private func joined(_ post: Post) -> Bool {
        joinedCommunityIDs.contains(post.community.id)
    }

    /// Whether a post belongs in a feed. Lists such as saved posts, profiles and search
    /// do not ask: they show everything and keep the blur.
    public func allows(_ post: Post, in place: FeedPlace) -> Bool {
        guard post.needsNSFWGuard, accountShowsNSFW else { return true }
        switch feedMode {
        case .show: return true
        case .hide: return false
        case .joinedOnly: return place == .chosen || joined(post)
        }
    }

    /// Whether the post's media starts blurred.
    public func blurs(_ post: Post) -> Bool {
        guard post.needsNSFWGuard, blur else { return false }
        return !(clearInJoined && joined(post))
    }
}
