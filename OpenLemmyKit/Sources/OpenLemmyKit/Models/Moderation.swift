import Foundation

/// A report about a post or a comment, as moderators see it.
public struct Report: Identifiable, Hashable, Sendable {
    public enum Subject: Hashable, Sendable {
        case post(Post)
        case comment(Comment)
    }

    /// The report's own id. Post and comment reports count separately, so `id` adds the kind.
    public var reportID: Int
    public var subject: Subject
    public var community: Community
    public var reason: String
    public var published: Date
    public var reporter: Person
    public var isResolved: Bool
    public var resolver: Person?
    /// The text when it was reported. The author may have edited it since.
    public var originalText: String

    public init(
        reportID: Int, subject: Subject, community: Community, reason: String, published: Date,
        reporter: Person, isResolved: Bool = false, resolver: Person? = nil, originalText: String = ""
    ) {
        self.reportID = reportID
        self.subject = subject
        self.community = community
        self.reason = reason
        self.published = published
        self.reporter = reporter
        self.isResolved = isResolved
        self.resolver = resolver
        self.originalText = originalText
    }

    public var id: String {
        switch subject {
        case .post: "post-\(reportID)"
        case .comment: "comment-\(reportID)"
        }
    }

    /// Who wrote what was reported.
    public var author: Person {
        switch subject {
        case let .post(post): post.creator
        case let .comment(comment): comment.creator
        }
    }

    public var isRemoved: Bool {
        switch subject {
        case let .post(post): post.isRemoved
        case let .comment(comment): comment.isRemoved
        }
    }

    /// True when the text is no longer what was reported.
    public var wasEdited: Bool {
        guard !originalText.isEmpty else { return false }
        return originalText != Self.text(of: subject)
    }

    static func text(of subject: Subject) -> String {
        switch subject {
        case let .post(post): postText(title: post.title, body: post.body, url: post.url?.absoluteString)
        case let .comment(comment): comment.content
        }
    }

    static func postText(title: String, body: String?, url: String?) -> String {
        [title, url, body].compactMap { $0.nilIfBlank }.joined(separator: "\n\n")
    }
}

/// Where a post is pinned to the top.
public enum PinPlace: Sendable, Hashable {
    case community
    /// The instance's front page. Admins only.
    case instance
}

/// Keeps somebody out of a community, or lets them back in.
public struct CommunityBan: Hashable, Sendable {
    public var personID: Int
    public var communityID: Int
    /// False lifts the ban.
    public var isBanned: Bool
    public var reason: String
    /// Nil for a ban without an end.
    public var expires: Date?
    /// With a ban: remove everything they wrote in the community. When lifting one: bring
    /// back what was removed with it, which only Lemmy 1.0 can do.
    public var includesContent: Bool

    public init(
        personID: Int, communityID: Int, isBanned: Bool, reason: String = "", expires: Date? = nil,
        includesContent: Bool = false
    ) {
        self.personID = personID
        self.communityID = communityID
        self.isBanned = isBanned
        self.reason = reason
        self.expires = expires
        self.includesContent = includesContent
    }
}

/// What a community's moderators can fill in.
public struct CommunityDraft: Hashable, Sendable {
    /// Part of the address; can't be changed later.
    public var name: String
    public var title: String
    /// One line about the community (Lemmy 1.0 and later).
    public var summary: String
    /// Description and rules, in markdown.
    public var sidebar: String
    public var isNSFW: Bool
    public var postingRestrictedToMods: Bool

    public static let maxTitleLength = 50
    public static let maxSummaryLength = 150
    public static let maxSidebarLength = 10_000

    public init(
        name: String = "", title: String = "", summary: String = "", sidebar: String = "",
        isNSFW: Bool = false, postingRestrictedToMods: Bool = false
    ) {
        self.name = name
        self.title = title
        self.summary = summary
        self.sidebar = sidebar
        self.isNSFW = isNSFW
        self.postingRestrictedToMods = postingRestrictedToMods
    }

    /// Letters, digits and underscores, the same as usernames.
    public static func isValidName(_ name: String) -> Bool {
        (3...20).contains(name.count) && name.wholeMatch(of: /[a-z0-9_]+/) != nil
    }
}

public enum CommunityImageKind: String, Sendable, Hashable {
    case icon, banner
}

public extension MyUser {
    /// Whether the instance lets you moderate there. Admins can, in every community.
    func canModerate(communityID: Int) -> Bool {
        isAdmin || moderates.contains { $0.id == communityID }
    }
}
