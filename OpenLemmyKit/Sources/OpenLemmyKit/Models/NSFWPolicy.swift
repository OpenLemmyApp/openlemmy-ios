import Foundation

/// Which NSFW posts the front page (All, Local, Subscribed) shows.
public enum NSFWFeedScope: String, CaseIterable, Codable, Sendable {
    /// Everything the instance sends.
    case all
    /// Only from communities you joined.
    case joined
}

/// Where NSFW media starts blurred.
public enum NSFWBlurScope: String, CaseIterable, Codable, Sendable {
    /// Everywhere, also on a community's page and a post's own page.
    case everywhere
    /// Only in lists that can come up in front of others: the front page, profiles,
    /// search and lists such as saved posts. Not on pages you open on purpose.
    case lists
    /// Nowhere.
    case nowhere
}

/// Where a post is shown, for `NSFWPolicy`.
public enum FeedPlace: Sendable {
    /// All, Local or Subscribed on the front page.
    case frontPage
    /// A list that mixes communities: a profile, search, saved posts, history.
    case list
    /// One community's page, a multi-community's feed or a post's own page: opened on purpose.
    case chosen
}

/// What the app does with NSFW posts: the account's own switches plus the app's finer ones.
public struct NSFWPolicy: Hashable, Sendable {
    /// The account's `show_nsfw`. When off the instance sends no NSFW posts at all.
    public var accountShowsNSFW: Bool
    /// Whether the front page shows NSFW posts at all.
    public var showOnFrontPage: Bool
    public var frontPageScope: NSFWFeedScope
    public var blurScope: NSFWBlurScope
    public var joinedCommunityIDs: Set<Int>

    public init(
        accountShowsNSFW: Bool, showOnFrontPage: Bool = true, frontPageScope: NSFWFeedScope = .all,
        blurScope: NSFWBlurScope = .everywhere, joinedCommunityIDs: Set<Int> = []
    ) {
        self.accountShowsNSFW = accountShowsNSFW
        self.showOnFrontPage = showOnFrontPage
        self.frontPageScope = frontPageScope
        self.blurScope = blurScope
        self.joinedCommunityIDs = joinedCommunityIDs
    }

    /// For guests: no NSFW on the front page, and blurred everywhere else.
    /// A guest has no age or choice on record, so All starts the way old Reddit did, safe.
    public static let signedOut = NSFWPolicy(accountShowsNSFW: true, showOnFrontPage: false)

    /// Whether a post belongs where it is shown. Only the front page leaves anything out:
    /// other places are ones you opened on purpose, and they keep the blur.
    public func allows(_ post: Post, in place: FeedPlace) -> Bool {
        guard post.needsNSFWGuard, accountShowsNSFW, place == .frontPage else { return true }
        guard showOnFrontPage else { return false }
        switch frontPageScope {
        case .all: return true
        case .joined: return joinedCommunityIDs.contains(post.community.id)
        }
    }

    /// Whether the post's media starts blurred there.
    public func blurs(_ post: Post, in place: FeedPlace) -> Bool {
        guard post.needsNSFWGuard else { return false }
        switch blurScope {
        case .everywhere: return true
        case .lists: return place != .chosen
        case .nowhere: return false
        }
    }
}
