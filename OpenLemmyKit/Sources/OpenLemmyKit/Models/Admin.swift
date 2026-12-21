import Foundation

// Running an instance: what its admins see and change.

/// Somebody asking for an account on an instance that wants an application first.
public struct RegistrationApplication: Identifiable, Hashable, Sendable {
    public enum State: Hashable, Sendable {
        case waiting
        case approved
        /// The reason is emailed to them, when they gave an address.
        case denied(reason: String?)
    }

    public var id: Int
    public var person: Person
    /// Their answer to the instance's application question.
    public var answer: String
    /// Admins see the address given at sign-up.
    public var email: String?
    public var isEmailVerified: Bool
    public var published: Date
    public var state: State
    /// The admin who approved or denied it.
    public var decidedBy: Person?

    public init(
        id: Int, person: Person, answer: String, email: String? = nil, isEmailVerified: Bool = false,
        published: Date, state: State = .waiting, decidedBy: Person? = nil
    ) {
        self.id = id
        self.person = person
        self.answer = answer
        self.email = email
        self.isEmailVerified = isEmailVerified
        self.published = published
        self.state = state
        self.decidedBy = decidedBy
    }

    /// Lemmy keeps no state of its own: an application is decided once an admin is on it,
    /// and approved when the account was let in.
    static func state(adminID: Int?, accepted: Bool, denyReason: String?) -> State {
        guard adminID != nil else { return .waiting }
        return accepted ? .approved : .denied(reason: denyReason.nilIfBlank)
    }
}

/// Banning someone from the whole instance, or lifting that ban.
public struct InstanceBan: Hashable, Sendable {
    public var personID: Int
    /// False lifts the ban.
    public var isBanned: Bool
    public var reason: String
    /// Nil for a ban without an end.
    public var expires: Date?
    /// With a ban: remove everything they wrote, everywhere. When lifting one: bring back
    /// what was removed with it, which only Lemmy 1.0 can do.
    public var includesContent: Bool

    public init(personID: Int, isBanned: Bool, reason: String = "", expires: Date? = nil, includesContent: Bool = false) {
        self.personID = personID
        self.isBanned = isBanned
        self.reason = reason
        self.expires = expires
        self.includesContent = includesContent
    }
}

/// Somebody banned from the instance.
public struct BannedPerson: Identifiable, Hashable, Sendable {
    public var person: Person
    /// Nil for a ban without an end.
    public var expires: Date?

    public var id: Int { person.id }

    public init(person: Person, expires: Date? = nil) {
        self.person = person
        self.expires = expires
    }
}

/// What an admin can delete for good, with everything under it.
public enum PurgeTarget: Hashable, Sendable {
    /// The account, its posts, comments and uploads.
    case person(Int)
    /// The community with all its posts and comments.
    case community(Int)
    /// The post with all its comments.
    case post(Int)
    /// The comment with all its replies.
    case comment(Int)

    var path: String {
        switch self {
        case .person: "admin/purge/person"
        case .community: "admin/purge/community"
        case .post: "admin/purge/post"
        case .comment: "admin/purge/comment"
        }
    }

    /// The request body; v3 and v4 name the fields the same way.
    func body(reason: String?) -> [String: JSONValue] {
        var body: [String: JSONValue] = [:]
        switch self {
        case let .person(id): body["person_id"] = .int(id)
        case let .community(id): body["community_id"] = .int(id)
        case let .post(id): body["post_id"] = .int(id)
        case let .comment(id): body["comment_id"] = .int(id)
        }
        if let reason { body["reason"] = .string(reason) }
        return body
    }
}

/// A report only admins handle: about a private message, or a whole community.
public struct AdminReport: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case messages
        /// Lemmy 1.0 and later.
        case communities
    }

    public enum Subject: Hashable, Sendable {
        case message(PrivateMessage)
        /// Lemmy 1.0 and later.
        case community(Community)
    }

    public var reportID: Int
    public var subject: Subject
    public var reason: String
    public var published: Date
    public var reporter: Person
    public var isResolved: Bool
    public var resolver: Person?
    /// The message text, or the community's name, title and summary, when it was reported.
    public var originalText: String
    /// Whether the message's sender is banned from this instance now.
    public var isSenderBanned: Bool

    public init(
        reportID: Int, subject: Subject, reason: String, published: Date, reporter: Person,
        isResolved: Bool = false, resolver: Person? = nil, originalText: String = "", isSenderBanned: Bool = false
    ) {
        self.reportID = reportID
        self.subject = subject
        self.reason = reason
        self.published = published
        self.reporter = reporter
        self.isResolved = isResolved
        self.resolver = resolver
        self.originalText = originalText
        self.isSenderBanned = isSenderBanned
    }

    /// Message and community reports count separately, so the id adds the kind.
    public var id: String {
        switch subject {
        case .message: "message-\(reportID)"
        case .community: "community-\(reportID)"
        }
    }
}

/// An image somebody uploaded to this instance, as admins see it.
public struct InstanceMedia: Identifiable, Hashable, Sendable {
    public var upload: Upload
    public var uploader: Person

    public init(upload: Upload, uploader: Person) {
        self.upload = upload
        self.uploader = uploader
    }

    public var id: String { upload.id }
}

/// Instance names as Lemmy stores them: lowercase, without a scheme or path.
public enum InstanceDomain {
    public static func clean(_ text: String) -> String? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let url = URL(string: value), let host = url.host(), url.scheme != nil { value = host }
        value = value.split(separator: "/").first.map(String.init) ?? ""
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-:")
        guard !value.isEmpty, value.contains("."), !value.hasPrefix("."), !value.hasSuffix("."),
              value.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        return value
    }
}
