import Foundation

/// A user's profile page: who they are and what they have done.
///
/// Lemmy has no karma (scores per person were dropped in 0.19), so the numbers shown are
/// post and comment counts.
public struct PersonProfile: Sendable, Hashable {
    public var person: Person
    public var bio: String?
    public var bannerURL: URL?
    public var joined: Date?
    public var postCount: Int
    public var commentCount: Int
    public var isBanned: Bool
    public var matrixID: String?
    public var moderates: [Community]

    public init(
        person: Person, bio: String? = nil, bannerURL: URL? = nil, joined: Date? = nil,
        postCount: Int = 0, commentCount: Int = 0, isBanned: Bool = false,
        matrixID: String? = nil, moderates: [Community] = []
    ) {
        self.person = person
        self.bio = bio
        self.bannerURL = bannerURL
        self.joined = joined
        self.postCount = postCount
        self.commentCount = commentCount
        self.isBanned = isBanned
        self.matrixID = matrixID
        self.moderates = moderates
    }
}

/// Where a comment was written, shown when comments appear outside their post
/// (profiles, saved items).
public struct CommentContext: Sendable, Hashable {
    public var postTitle: String
    public var community: Community?

    public init(postTitle: String, community: Community? = nil) {
        self.postTitle = postTitle
        self.community = community
    }
}

public enum ProfileImageKind: Sendable, Hashable {
    case avatar, banner
}

/// Limits Lemmy enforces on profile text, checked here so the user sees them while typing.
public enum ProfileLimits {
    public static let bio = 300
    public static let displayName = 50
}

/// Lemmy 0.19 pages with numbers, Lemmy 1.0 with opaque cursors. Both travel as the
/// `nextCursor` string of a `Page`; this turns a page number into one and back.
enum PageNumber {
    static let size = 20

    static func current(_ cursor: String?) -> Int { cursor.flatMap(Int.init) ?? 1 }

    static func next(after page: Int, received: Int) -> String? {
        received >= size ? String(page + 1) : nil
    }
}

extension Comment {
    func withContext(post title: String?, community: Community?) -> Comment {
        guard let title else { return self }
        var copy = self
        copy.context = CommentContext(postTitle: title, community: community)
        return copy
    }
}
