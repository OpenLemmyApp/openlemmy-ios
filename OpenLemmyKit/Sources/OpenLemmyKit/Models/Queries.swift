import Foundation

public enum ListingType: String, CaseIterable, Sendable, Codable, Hashable {
    case subscribed, local, all

    var v3: String {
        switch self {
        case .subscribed: "Subscribed"
        case .local: "Local"
        case .all: "All"
        }
    }

    var v4: String { rawValue }
}

/// The time window for "Top" sorting.
public enum TopWindow: String, CaseIterable, Sendable, Codable, Hashable {
    case hour, sixHours, twelveHours, day, week, month, threeMonths, sixMonths, nineMonths, year, all

    /// v4 takes the window as seconds; `nil` means all time.
    var seconds: Int? {
        let hour = 3600, day = 86_400
        switch self {
        case .hour: return hour
        case .sixHours: return 6 * hour
        case .twelveHours: return 12 * hour
        case .day: return day
        case .week: return 7 * day
        case .month: return 30 * day
        case .threeMonths: return 91 * day
        case .sixMonths: return 182 * day
        case .nineMonths: return 273 * day
        case .year: return 365 * day
        case .all: return nil
        }
    }

    /// v3 encodes the window into the sort name, e.g. `TopWeek`.
    var v3Sort: String {
        switch self {
        case .hour: "TopHour"
        case .sixHours: "TopSixHour"
        case .twelveHours: "TopTwelveHour"
        case .day: "TopDay"
        case .week: "TopWeek"
        case .month: "TopMonth"
        case .threeMonths: "TopThreeMonths"
        case .sixMonths: "TopSixMonths"
        case .nineMonths: "TopNineMonths"
        case .year: "TopYear"
        case .all: "TopAll"
        }
    }
}

public enum PostSort: Hashable, Sendable, Codable {
    case active, hot, scaled, new, old, mostComments, newComments, controversial
    case top(TopWindow)

    public static let simpleCases: [PostSort] = [.hot, .active, .scaled, .new, .old, .mostComments, .newComments, .controversial]

    var v3: String {
        switch self {
        case .active: "Active"
        case .hot: "Hot"
        case .scaled: "Scaled"
        case .new: "New"
        case .old: "Old"
        case .mostComments: "MostComments"
        case .newComments: "NewComments"
        case .controversial: "Controversial"
        case let .top(window): window.v3Sort
        }
    }

    var v4: (sort: String, timeRange: Int?) {
        switch self {
        case .active: ("active", nil)
        case .hot: ("hot", nil)
        case .scaled: ("scaled", nil)
        case .new: ("new", nil)
        case .old: ("old", nil)
        case .mostComments: ("most_comments", nil)
        case .newComments: ("new_comments", nil)
        case .controversial: ("controversial", nil)
        case let .top(window): ("top", window.seconds)
        }
    }
}

public enum CommentSort: String, CaseIterable, Sendable, Codable, Hashable {
    case hot, top, new, old, controversial

    var v3: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    var v4: String { rawValue }
}

/// Which posts to list. Leave `community` empty for the front page.
public struct PostQuery: Sendable, Hashable {
    public enum CommunityRef: Sendable, Hashable {
        case id(Int)
        /// `name` or `name@host`.
        case name(String)
    }

    public var listing: ListingType
    public var sort: PostSort
    public var community: CommunityRef?
    /// A multi-community's feed (Lemmy 1.0 and later). Takes the place of `community`.
    public var multiCommunityID: Int?
    /// Only posts with this tag (Lemmy 1.0 and later).
    public var tagID: Int?
    public var cursor: String?
    public var limit: Int

    public init(
        listing: ListingType = .all,
        sort: PostSort = .hot,
        community: CommunityRef? = nil,
        multiCommunityID: Int? = nil,
        tagID: Int? = nil,
        cursor: String? = nil,
        limit: Int = 25
    ) {
        self.listing = listing
        self.sort = sort
        self.community = community
        self.multiCommunityID = multiCommunityID
        self.tagID = tagID
        self.cursor = cursor
        self.limit = limit
    }
}

public struct CommentQuery: Sendable, Hashable {
    public var postID: Int
    public var parentID: Int?
    public var sort: CommentSort
    public var maxDepth: Int
    public var limit: Int

    public init(postID: Int, parentID: Int? = nil, sort: CommentSort = .hot, maxDepth: Int = 8, limit: Int = 50) {
        self.postID = postID
        self.parentID = parentID
        self.sort = sort
        self.maxDepth = maxDepth
        self.limit = limit
    }
}
