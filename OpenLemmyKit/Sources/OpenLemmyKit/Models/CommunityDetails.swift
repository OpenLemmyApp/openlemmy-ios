import Foundation

/// Everything the community page shows: the community, its long description, numbers,
/// moderators, and where the signed-in user stands with it.
public struct CommunityDetails: Sendable {
    public struct Stats: Hashable, Sendable {
        public var subscribers: Int
        /// Subscribers on the community's own instance.
        public var localSubscribers: Int?
        public var posts: Int
        public var comments: Int
        public var activeDay: Int
        public var activeWeek: Int
        public var activeMonth: Int
        public var activeHalfYear: Int

        public init(
            subscribers: Int = 0, localSubscribers: Int? = nil, posts: Int = 0, comments: Int = 0,
            activeDay: Int = 0, activeWeek: Int = 0, activeMonth: Int = 0, activeHalfYear: Int = 0
        ) {
            self.subscribers = subscribers
            self.localSubscribers = localSubscribers
            self.posts = posts
            self.comments = comments
            self.activeDay = activeDay
            self.activeWeek = activeWeek
            self.activeMonth = activeMonth
            self.activeHalfYear = activeHalfYear
        }
    }

    public var community: Community
    /// The community's sidebar in markdown. Lemmy has no separate rules field: communities
    /// write their rules here.
    public var sidebar: String?
    public var stats: Stats
    public var created: Date?
    public var moderators: [Person]
    public var subscription: SubscriptionState
    public var isBlocked: Bool
    /// Whether the signed-in user is banned from this community.
    public var isBanned: Bool
    /// Only moderators may post.
    public var postingRestrictedToMods: Bool
    /// The tags its moderators made for posts (Lemmy 1.0 and later).
    public var tags: [PostTag]
    /// Lemmy 1.0 and later.
    public var notifications: CommunityNotifications
    /// Deleted by its moderators, who can bring it back.
    public var isDeleted: Bool
    /// Removed by the instance's admins.
    public var isRemoved: Bool
    /// The texts and switches as stored, for editing.
    public var draft: CommunityDraft

    public init(
        community: Community, sidebar: String? = nil, stats: Stats = .init(), created: Date? = nil,
        moderators: [Person] = [], subscription: SubscriptionState = .notSubscribed,
        isBlocked: Bool = false, isBanned: Bool = false, postingRestrictedToMods: Bool = false,
        tags: [PostTag] = [], notifications: CommunityNotifications = .repliesAndMentions,
        isDeleted: Bool = false, isRemoved: Bool = false, draft: CommunityDraft = CommunityDraft()
    ) {
        self.community = community
        self.sidebar = sidebar
        self.stats = stats
        self.created = created
        self.moderators = moderators
        self.subscription = subscription
        self.isBlocked = isBlocked
        self.isBanned = isBanned
        self.postingRestrictedToMods = postingRestrictedToMods
        self.tags = tags
        self.notifications = notifications
        self.isDeleted = isDeleted
        self.isRemoved = isRemoved
        self.draft = draft
    }
}
