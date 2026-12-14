import Foundation

/// How the community directory is ordered.
public enum CommunitySort: String, CaseIterable, Sendable, Codable, Hashable {
    /// Most people active in the last month.
    case active
    /// Most members.
    case members
    /// Newest first.
    case new

    /// v3 has no community sorts of its own; it reads post sorts this way.
    var v3: String {
        switch self {
        case .active: "TopMonth"
        case .members: "TopAll"
        case .new: "New"
        }
    }

    var v4: String {
        switch self {
        case .active: "active_monthly"
        case .members: "subscribers"
        case .new: "new"
        }
    }
}

public struct CommunityListQuery: Sendable, Hashable {
    /// `.all` or `.local`. `.subscribed` also works but the side menu already lists those.
    public var listing: ListingType
    public var sort: CommunitySort
    public var showNSFW: Bool
    public var cursor: String?
    public var limit: Int

    public init(
        listing: ListingType = .all, sort: CommunitySort = .active, showNSFW: Bool = false,
        cursor: String? = nil, limit: Int = 30
    ) {
        self.listing = listing
        self.sort = sort
        self.showNSFW = showNSFW
        self.cursor = cursor
        self.limit = limit
    }
}

/// One row of the community directory.
public struct CommunityListItem: Identifiable, Hashable, Sendable {
    public var community: Community
    public var subscription: SubscriptionState
    public var activeMonth: Int?
    public var posts: Int?

    public var id: Int { community.id }

    public init(community: Community, subscription: SubscriptionState, activeMonth: Int? = nil, posts: Int? = nil) {
        self.community = community
        self.subscription = subscription
        self.activeMonth = activeMonth
        self.posts = posts
    }
}
