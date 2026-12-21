import Foundation

// Version-independent models for reading and discovery (Phase 2 of API_COVERAGE.md).

// MARK: Search

/// What a search looks for.
public enum SearchKind: String, CaseIterable, Sendable, Codable, Hashable {
    case all, posts, comments, communities, people
    /// Posts whose link matches the term.
    case links
    /// Posts matching the term that are a picture or a video.
    case media
}

public struct SearchQuery: Sendable, Hashable {
    public var term: String
    public var kind: SearchKind
    public var listing: ListingType
    /// Only inside this community.
    public var communityID: Int?
    /// Only what this person wrote.
    public var creatorID: Int?
    public var cursor: String?
    public var limit: Int

    public init(
        term: String, kind: SearchKind = .all, listing: ListingType = .all,
        communityID: Int? = nil, creatorID: Int? = nil, cursor: String? = nil, limit: Int = 20
    ) {
        self.term = term
        self.kind = kind
        self.listing = listing
        self.communityID = communityID
        self.creatorID = creatorID
        self.cursor = cursor
        self.limit = limit
    }
}

public struct SearchResults: Sendable, Hashable {
    /// The object an address or link in the search term points to, shown above the rest.
    public var resolved: ResolvedObject?
    public var posts: [Post]
    public var comments: [Comment]
    public var communities: [Community]
    public var people: [Person]
    public var nextCursor: String?

    public init(
        resolved: ResolvedObject? = nil, posts: [Post] = [], comments: [Comment] = [],
        communities: [Community] = [], people: [Person] = [], nextCursor: String? = nil
    ) {
        self.resolved = resolved
        self.posts = posts
        self.comments = comments
        self.communities = communities
        self.people = people
        self.nextCursor = nextCursor
    }

    public var isEmpty: Bool {
        resolved == nil && posts.isEmpty && comments.isEmpty && communities.isEmpty && people.isEmpty
    }

    public var count: Int { posts.count + comments.count + communities.count + people.count }
}

/// Something a link or address turned out to be.
public enum ResolvedObject: Sendable, Hashable {
    case post(Post)
    case comment(Comment)
    case community(Community)
    case person(Person)
    case multiCommunity(MultiCommunity)
}

// MARK: Links

/// What a web page says about itself, for the preview while writing a post.
public struct LinkMetadata: Sendable, Hashable {
    public var title: String?
    public var summary: String?
    public var imageURL: URL?
    public var contentType: String?
    public var embedVideoURL: URL?

    public init(title: String? = nil, summary: String? = nil, imageURL: URL? = nil, contentType: String? = nil, embedVideoURL: URL? = nil) {
        self.title = title
        self.summary = summary
        self.imageURL = imageURL
        self.contentType = contentType
        self.embedVideoURL = embedVideoURL
    }

    public var isEmpty: Bool { title == nil && summary == nil && imageURL == nil }
}

// MARK: History

/// Which of your votes to list.
public enum VoteFilter: String, CaseIterable, Sendable, Hashable {
    case upvoted, downvoted
}

// MARK: People

public enum PeopleSort: String, CaseIterable, Sendable, Codable, Hashable {
    case new, old, postScore, commentScore

    var v4: String {
        switch self {
        case .new: "new"
        case .old: "old"
        case .postScore: "post_score"
        case .commentScore: "comment_score"
        }
    }
}

public struct PeopleQuery: Sendable, Hashable {
    /// `.all` or `.local`.
    public var listing: ListingType
    public var sort: PeopleSort
    public var term: String?
    public var cursor: String?
    public var limit: Int

    public init(listing: ListingType = .local, sort: PeopleSort = .postScore, term: String? = nil, cursor: String? = nil, limit: Int = 30) {
        self.listing = listing
        self.sort = sort
        self.term = term
        self.cursor = cursor
        self.limit = limit
    }
}

/// A person in the user directory, with what they have written.
public struct PersonSummary: Identifiable, Sendable, Hashable {
    public var person: Person
    public var postCount: Int
    public var commentCount: Int
    public var joined: Date?
    public var isBanned: Bool

    public var id: Int { person.id }

    public init(person: Person, postCount: Int = 0, commentCount: Int = 0, joined: Date? = nil, isBanned: Bool = false) {
        self.person = person
        self.postCount = postCount
        self.commentCount = commentCount
        self.joined = joined
        self.isBanned = isBanned
    }
}

// MARK: Instances

/// How an instance relates to the one you are on.
public enum FederationKind: String, CaseIterable, Sendable, Codable, Hashable {
    /// Content has been exchanged with it.
    case linked
    /// On the allow list (instances that only federate with chosen ones).
    case allowed
    /// Blocked by this instance's admins.
    case blocked
}

public struct KnownInstance: Identifiable, Sendable, Hashable {
    public var id: Int
    public var domain: String
    /// `lemmy`, `piefed`, `mastodon`, … when known.
    public var software: String?
    public var version: String?
    public var firstSeen: Date?
    public var name: String?
    public var iconURL: URL?

    public init(id: Int, domain: String, software: String? = nil, version: String? = nil, firstSeen: Date? = nil, name: String? = nil, iconURL: URL? = nil) {
        self.id = id
        self.domain = domain
        self.software = software.nilIfBlank
        self.version = version.nilIfBlank
        self.firstSeen = firstSeen
        self.name = name.nilIfBlank
        self.iconURL = iconURL
    }
}

// MARK: Moderation log

/// What a moderator or admin did. `isRevert` on the entry turns "removed" into "restored" and so on.
public enum ModlogAction: String, CaseIterable, Sendable, Codable, Hashable {
    case removePost, lockPost, featurePost, removeComment, lockComment
    case removeCommunity, hideCommunity, changeCommunityVisibility
    case banFromCommunity, addModerator, transferCommunity
    case ban, addAdmin
    case purgePerson, purgeCommunity, purgePost, purgeComment
    case blockInstance, allowInstance
    case warnPost, warnComment
    case other

    init(v4 kind: String) {
        switch kind {
        case "mod_remove_post": self = .removePost
        case "mod_lock_post": self = .lockPost
        case "admin_feature_post_site", "mod_feature_post_community": self = .featurePost
        case "mod_remove_comment": self = .removeComment
        case "mod_lock_comment": self = .lockComment
        case "admin_remove_community": self = .removeCommunity
        case "mod_change_community_visibility": self = .changeCommunityVisibility
        case "mod_ban_from_community": self = .banFromCommunity
        case "mod_add_to_community": self = .addModerator
        case "mod_transfer_community": self = .transferCommunity
        case "admin_ban": self = .ban
        case "admin_add": self = .addAdmin
        case "admin_purge_person": self = .purgePerson
        case "admin_purge_community": self = .purgeCommunity
        case "admin_purge_post": self = .purgePost
        case "admin_purge_comment": self = .purgeComment
        case "admin_block_instance": self = .blockInstance
        case "admin_allow_instance": self = .allowInstance
        case "mod_warn_post": self = .warnPost
        case "mod_warn_comment": self = .warnComment
        default: self = .other
        }
    }
}

/// Filters for the moderation log. `action` narrows it to one kind of action.
public enum ModlogFilter: String, CaseIterable, Sendable, Codable, Hashable {
    case all, removedPosts, removedComments, bans, communityBans, moderators, locks, features, purges

    var v3: String {
        switch self {
        case .all: "All"
        case .removedPosts: "ModRemovePost"
        case .removedComments: "ModRemoveComment"
        case .bans: "ModBan"
        case .communityBans: "ModBanFromCommunity"
        case .moderators: "ModAddCommunity"
        case .locks: "ModLockPost"
        case .features: "ModFeaturePost"
        case .purges: "AdminPurgePost"
        }
    }

    var v4: String {
        switch self {
        case .all: "all"
        case .removedPosts: "mod_remove_post"
        case .removedComments: "mod_remove_comment"
        case .bans: "admin_ban"
        case .communityBans: "mod_ban_from_community"
        case .moderators: "mod_add_to_community"
        case .locks: "mod_lock_post"
        case .features: "mod_feature_post_community"
        case .purges: "admin_purge_post"
        }
    }
}

public struct ModlogQuery: Sendable, Hashable {
    public var communityID: Int?
    public var filter: ModlogFilter
    public var cursor: String?
    public var limit: Int

    public init(communityID: Int? = nil, filter: ModlogFilter = .all, cursor: String? = nil, limit: Int = 30) {
        self.communityID = communityID
        self.filter = filter
        self.cursor = cursor
        self.limit = limit
    }
}

public struct ModlogEntry: Identifiable, Sendable, Hashable {
    /// Unique across kinds: v3 numbers each kind of action separately.
    public var id: String
    public var action: ModlogAction
    /// The action was undone: restored, unlocked, unbanned, removed as moderator.
    public var isRevert: Bool
    public var reason: String?
    public var published: Date
    /// When a ban runs out.
    public var expires: Date?
    /// Hidden by some instances, which then send no moderator.
    public var moderator: Person?
    public var person: Person?
    public var community: Community?
    public var postID: Int?
    public var postTitle: String?
    public var commentID: Int?
    public var commentText: String?
    public var instanceDomain: String?

    public init(
        id: String, action: ModlogAction, isRevert: Bool = false, reason: String? = nil,
        published: Date, expires: Date? = nil, moderator: Person? = nil, person: Person? = nil,
        community: Community? = nil, postID: Int? = nil, postTitle: String? = nil,
        commentID: Int? = nil, commentText: String? = nil, instanceDomain: String? = nil
    ) {
        self.id = id
        self.action = action
        self.isRevert = isRevert
        self.reason = reason.nilIfBlank
        self.published = published
        self.expires = expires
        self.moderator = moderator
        self.person = person
        self.community = community
        self.postID = postID
        self.postTitle = postTitle
        self.commentID = commentID
        self.commentText = commentText
        self.instanceDomain = instanceDomain
    }
}

// MARK: Custom emojis

public struct CustomEmoji: Identifiable, Sendable, Hashable {
    public var id: Int
    /// Typed as `:shortcode:`.
    public var shortcode: String
    public var imageURL: URL
    public var altText: String
    public var category: String
    public var keywords: [String]

    public init(id: Int, shortcode: String, imageURL: URL, altText: String, category: String, keywords: [String] = []) {
        self.id = id
        self.shortcode = shortcode
        self.imageURL = imageURL
        self.altText = altText
        self.category = category
        self.keywords = keywords
    }

    /// How Lemmy's web app writes a picked emoji into a post or comment.
    public var markdown: String { "![\(altText)](\(imageURL.absoluteString) \"emoji \(shortcode)\")" }
}

// MARK: Multi-communities

/// A feed made of several communities, put together by someone (Lemmy 1.0 and later).
public struct MultiCommunity: Identifiable, Sendable, Hashable {
    public var id: Int
    public var name: String
    public var title: String
    public var summary: String?
    public var sidebar: String?
    public var apID: URL?
    public var owner: Person?
    public var isLocal: Bool
    public var subscribers: Int
    public var communityCount: Int
    public var subscription: SubscriptionState

    public init(
        id: Int, name: String, title: String, summary: String? = nil, sidebar: String? = nil,
        apID: URL? = nil, owner: Person? = nil, isLocal: Bool = true, subscribers: Int = 0,
        communityCount: Int = 0, subscription: SubscriptionState = .notSubscribed
    ) {
        self.id = id
        self.name = name
        self.title = title
        self.summary = summary
        self.sidebar = sidebar
        self.apID = apID
        self.owner = owner
        self.isLocal = isLocal
        self.subscribers = subscribers
        self.communityCount = communityCount
        self.subscription = subscription
    }

    public var host: String? { apID?.host() }
    public var fullName: String { host.map { "\(name)@\($0)" } ?? name }
}

public enum MultiCommunitySort: String, CaseIterable, Sendable, Codable, Hashable {
    case subscribers, communities, new

    var v4: String { rawValue }
}

public struct MultiCommunityQuery: Sendable, Hashable {
    public var listing: ListingType
    public var sort: MultiCommunitySort
    public var term: String?
    public var cursor: String?
    public var limit: Int

    public init(listing: ListingType = .all, sort: MultiCommunitySort = .subscribers, term: String? = nil, cursor: String? = nil, limit: Int = 30) {
        self.listing = listing
        self.sort = sort
        self.term = term
        self.cursor = cursor
        self.limit = limit
    }
}

public struct MultiCommunityDetails: Sendable, Hashable {
    public var multi: MultiCommunity
    public var communities: [Community]

    public init(multi: MultiCommunity, communities: [Community]) {
        self.multi = multi
        self.communities = communities
    }
}

// MARK: Post tags

/// A label a community's moderators made for its posts (Lemmy 1.0 and later).
public struct PostTag: Identifiable, Sendable, Hashable {
    public var id: Int
    public var name: String
    public var displayName: String?
    public var summary: String?
    /// `color01` … `color10`, or nil.
    public var color: String?

    public init(id: Int, name: String, displayName: String? = nil, summary: String? = nil, color: String? = nil) {
        self.id = id
        self.name = name
        self.displayName = displayName.nilIfBlank
        self.summary = summary.nilIfBlank
        self.color = color
    }

    public var shownName: String { displayName ?? name }

    /// 1 … 10 from `color01` … `color10`.
    public var colorIndex: Int? {
        guard let color, color.hasPrefix("color") else { return nil }
        return Int(color.dropFirst(5))
    }
}

// MARK: What an API version offers

public extension LemmyClient {
    /// The user directory, multi-communities, post tags and the hidden and read lists
    /// arrived with Lemmy 1.0.
    var hasPeopleDirectory: Bool { apiVersion == .v4 }
    var hasMultiCommunities: Bool { apiVersion == .v4 }
    var hasPostTags: Bool { apiVersion == .v4 }
    var hasReadAndHiddenHistory: Bool { apiVersion == .v4 }
    var hasPersonNotes: Bool { apiVersion == .v4 }
    var hasNotificationSettings: Bool { apiVersion == .v4 }
    var hasInvites: Bool { apiVersion == .v4 }
    var hasCommunitySummary: Bool { apiVersion == .v4 }
    var hasCommunityReports: Bool { apiVersion == .v4 }
    /// Locking comments, warnings, managing post tags, private communities and join requests.
    var hasLemmy1Moderation: Bool { apiVersion == .v4 }
    /// Lifting a ban can bring back what was removed with it.
    var canRestoreBannedContent: Bool { apiVersion == .v4 }
}
