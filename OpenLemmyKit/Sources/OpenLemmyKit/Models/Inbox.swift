import Foundation

/// A private message between two people.
public struct PrivateMessage: Identifiable, Hashable, Sendable {
    public var id: Int
    public var content: String
    public var creator: Person
    public var recipient: Person
    public var published: Date
    public var updated: Date?
    public var isDeleted: Bool
    public var apID: URL?

    public init(
        id: Int, content: String, creator: Person, recipient: Person, published: Date,
        updated: Date? = nil, isDeleted: Bool = false, apID: URL? = nil
    ) {
        self.id = id
        self.content = content
        self.creator = creator
        self.recipient = recipient
        self.published = published
        self.updated = updated
        self.isDeleted = isDeleted
        self.apID = apID
    }

    /// The person on the other side, seen from `me`.
    public func otherPerson(me: Int) -> Person {
        creator.id == me ? recipient : creator
    }
}

/// Which part of the inbox to show.
public enum InboxFilter: String, CaseIterable, Hashable, Sendable {
    case all, replies, mentions, messages
    /// Everything except private messages, which have a tab of their own.
    case notifications
}

/// Why an item is in the inbox.
public enum InboxKind: String, Hashable, Sendable {
    case reply, mention, message
    /// A new post or comment where you asked to be notified (Lemmy 1.0).
    case subscribed
    /// A moderator acted on your content (Lemmy 1.0).
    case modAction
}

/// What an inbox item carries.
public enum InboxContent: Hashable, Sendable {
    case comment(Comment)
    case post(Post)
    case message(PrivateMessage)
    /// A moderator action, already put into words by the server's data.
    case modAction(ModAction)
}

/// The parts of a moderator action the inbox shows.
public struct ModAction: Hashable, Sendable {
    /// The server's name for the action, such as `remove_post`.
    public var kind: String
    /// True when the action was undone, for example a removed comment restored.
    public var isRevert: Bool
    public var reason: String?
    public var postID: Int?
    public var commentID: Int?
    public var communityName: String?

    public init(
        kind: String, isRevert: Bool = false, reason: String? = nil, postID: Int? = nil,
        commentID: Int? = nil, communityName: String? = nil
    ) {
        self.kind = kind
        self.isRevert = isRevert
        self.reason = reason
        self.postID = postID
        self.commentID = commentID
        self.communityName = communityName
    }
}

/// How the server marks one item read; it differs by API version and item type.
public enum InboxReadKey: Hashable, Sendable {
    case reply(Int)
    case mention(Int)
    case message(Int)
    case notification(Int)
}

/// One row of the inbox.
public struct InboxItem: Identifiable, Hashable, Sendable {
    public var kind: InboxKind
    public var content: InboxContent
    public var isRead: Bool
    public var published: Date
    public var readKey: InboxReadKey

    public var id: InboxReadKey { readKey }

    public init(kind: InboxKind, content: InboxContent, isRead: Bool, published: Date, readKey: InboxReadKey) {
        self.kind = kind
        self.content = content
        self.isRead = isRead
        self.published = published
        self.readKey = readKey
    }

    public var message: PrivateMessage? {
        if case let .message(message) = content { message } else { nil }
    }
}

/// Unread items waiting in the inbox.
public struct UnreadCounts: Hashable, Sendable {
    /// Every unread item: replies, mentions, messages and other notifications.
    public var total: Int
    /// Split by kind when the server gives it (Lemmy 0.19 does, 1.0 gives only the total).
    public var replies: Int?
    public var mentions: Int?
    public var messages: Int?

    public init(total: Int, replies: Int? = nil, mentions: Int? = nil, messages: Int? = nil) {
        self.total = total
        self.replies = replies
        self.mentions = mentions
        self.messages = messages
    }

    public static let zero = UnreadCounts(total: 0)

    /// Unread items that are not private messages.
    public var notifications: Int { max(0, total - (messages ?? 0)) }
}

/// Chats built from a list of messages: one per person, newest first.
public struct Conversation: Identifiable, Hashable, Sendable {
    public var person: Person
    /// Newest first.
    public var messages: [InboxItem]

    public var id: Int { person.id }
    public var latest: InboxItem? { messages.first }
    public var hasUnread: Bool { messages.contains { !$0.isRead && $0.message?.creator.id == person.id } }

    public init(person: Person, messages: [InboxItem]) {
        self.person = person
        self.messages = messages
    }

    /// Groups message items by the other person. Items that are not messages are skipped.
    public static func group(_ items: [InboxItem], me: Int) -> [Conversation] {
        var order: [Int] = []
        var byPerson: [Int: Conversation] = [:]
        for item in items.sorted(by: { $0.published > $1.published }) {
            guard let message = item.message else { continue }
            let other = message.otherPerson(me: me)
            if byPerson[other.id] == nil {
                order.append(other.id)
                byPerson[other.id] = Conversation(person: other, messages: [])
            }
            // The same message can arrive twice: once as sent here, once from the server.
            if !(byPerson[other.id]!.messages.contains { $0.message?.id == message.id }) {
                byPerson[other.id]!.messages.append(item)
            }
        }
        return order.compactMap { byPerson[$0] }
    }
}
