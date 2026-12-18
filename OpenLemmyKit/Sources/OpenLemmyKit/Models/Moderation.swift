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
    /// Who can see and join it. Only Lemmy 1.0 lets you choose; older versions keep `.public`.
    public var visibility: CommunityVisibility

    public static let maxTitleLength = 50
    public static let maxSummaryLength = 150
    public static let maxSidebarLength = 10_000

    public init(
        name: String = "", title: String = "", summary: String = "", sidebar: String = "",
        isNSFW: Bool = false, postingRestrictedToMods: Bool = false, visibility: CommunityVisibility = .public
    ) {
        self.name = name
        self.title = title
        self.summary = summary
        self.sidebar = sidebar
        self.isNSFW = isNSFW
        self.postingRestrictedToMods = postingRestrictedToMods
        self.visibility = visibility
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

/// Who can see and join a community (Lemmy 1.0 and later).
public enum CommunityVisibility: String, Sendable, Hashable, CaseIterable {
    /// Anyone, on any instance.
    case `public`
    /// Anyone with the link, but it is left out of lists and the Local and All feeds.
    case unlisted
    /// Only this instance; it does not federate. Guests can read it.
    case localOnlyPublic = "local_only_public"
    /// Only people signed in on this instance.
    case localOnlyPrivate = "local_only_private"
    /// Moderators approve each person who asks to join before they can read or post.
    case `private`
}

/// One vote on a post or a comment, as moderators and admins see it.
public struct VoteRecord: Identifiable, Hashable, Sendable {
    public var voter: Person
    public var isUpvote: Bool

    public init(voter: Person, isUpvote: Bool) {
        self.voter = voter
        self.isUpvote = isUpvote
    }

    public var id: Int { voter.id }
}

/// Somebody who asked to join a private community (Lemmy 1.0 and later).
public struct PendingFollower: Identifiable, Hashable, Sendable {
    public enum State: Sendable, Hashable { case waiting, approved, denied }

    public var person: Person
    public var community: Community
    public var state: State
    /// Nobody from this person's instance follows the community yet. Approving them starts
    /// sending its posts to that instance.
    public var isNewInstance: Bool

    public init(person: Person, community: Community, state: State = .waiting, isNewInstance: Bool = false) {
        self.person = person
        self.community = community
        self.state = state
        self.isNewInstance = isNewInstance
    }

    public var id: String { "\(community.id)-\(person.id)" }
}

/// The name, label and color of a post tag, for making or changing one.
public struct TagDraft: Hashable, Sendable {
    /// Part of its address; can't be changed later.
    public var name: String
    public var displayName: String
    public var summary: String
    /// 1 … 10.
    public var colorIndex: Int

    public static let maxSummaryLength = 150

    public init(name: String = "", displayName: String = "", summary: String = "", colorIndex: Int = 1) {
        self.name = name
        self.displayName = displayName
        self.summary = summary
        self.colorIndex = colorIndex
    }

    public init(_ tag: PostTag) {
        self.init(name: tag.name, displayName: tag.displayName ?? "", summary: tag.summary ?? "",
                  colorIndex: tag.colorIndex ?? 1)
    }

    /// Small letters, digits and underscores, 3 to 20 of them, like community names.
    public static func isValidName(_ name: String) -> Bool { CommunityDraft.isValidName(name) }

    /// `color01` … `color10`, as the instance stores it.
    var colorValue: String { String(format: "color%02d", min(max(colorIndex, 1), 10)) }
}

/// What is waiting for a moderator's attention.
public struct ModerationCounts: Hashable, Sendable {
    public var reports: Int
    /// People asking to join private communities (Lemmy 1.0 and later).
    public var pendingFollowers: Int
    /// Sign-up applications waiting for an admin; only counted for admins.
    public var applications: Int
    /// Reports about private messages, counted apart on Lemmy 0.19 only. On 1.0 they are
    /// part of `reports`.
    public var messageReports: Int

    public init(reports: Int = 0, pendingFollowers: Int = 0, applications: Int = 0, messageReports: Int = 0) {
        self.reports = reports
        self.pendingFollowers = pendingFollowers
        self.applications = applications
        self.messageReports = messageReports
    }
}
