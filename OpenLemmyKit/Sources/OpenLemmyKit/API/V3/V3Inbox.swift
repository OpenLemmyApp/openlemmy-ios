import Foundation

// Inbox wire types for Lemmy API v3: replies, mentions and private messages are three lists.

extension V3 {
    /// A reply or mention: the comment view plus a small record that holds the read state.
    struct InboxCommentView: Decodable {
        struct Ref: Decodable {
            let id: Int
            let read: Bool?
            let published: Date
        }
        enum Keys: String, CodingKey { case comment_reply, person_mention }

        let ref: Ref
        let isMention: Bool
        let view: CommentView

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: Keys.self)
            if let reply = try container.decodeIfPresent(Ref.self, forKey: .comment_reply) {
                ref = reply
                isMention = false
            } else {
                ref = try container.decode(Ref.self, forKey: .person_mention)
                isMention = true
            }
            view = try CommentView(from: decoder)
        }

        var item: InboxItem {
            InboxItem(
                kind: isMention ? .mention : .reply, content: .comment(view.model),
                isRead: ref.read ?? false, published: ref.published,
                readKey: isMention ? .mention(ref.id) : .reply(ref.id)
            )
        }
    }

    struct GetRepliesResponse: Decodable { let replies: [InboxCommentView] }
    struct GetMentionsResponse: Decodable { let mentions: [InboxCommentView] }

    struct PrivateMessage: Decodable {
        let id: Int
        let content: String
        let deleted: Bool?
        let read: Bool?
        let published: Date
        let updated: Date?
        let ap_id: String?
    }

    struct PrivateMessageView: Decodable {
        let private_message: PrivateMessage
        let creator: Person
        let recipient: Person

        var model: OpenLemmyKit.PrivateMessage {
            .init(
                id: private_message.id, content: private_message.content, creator: creator.model,
                recipient: recipient.model, published: private_message.published,
                updated: private_message.updated, isDeleted: private_message.deleted ?? false,
                apID: private_message.ap_id.nonEmptyURL
            )
        }

        var item: InboxItem {
            InboxItem(
                kind: .message, content: .message(model), isRead: private_message.read ?? false,
                published: private_message.published, readKey: .message(private_message.id)
            )
        }
    }

    struct PrivateMessagesResponse: Decodable { let private_messages: [PrivateMessageView] }
    struct PrivateMessageResponse: Decodable { let private_message_view: PrivateMessageView }

    struct UnreadCountResponse: Decodable {
        let replies: Int?
        let mentions: Int?
        let private_messages: Int?
    }

    struct CreatePrivateMessageBody: Encodable {
        let content: String
        let recipient_id: Int
    }

    struct EditPrivateMessageBody: Encodable {
        let private_message_id: Int
        let content: String
    }

    struct DeletePrivateMessageBody: Encodable {
        let private_message_id: Int
        let deleted: Bool
    }

    struct MarkReplyReadBody: Encodable {
        let comment_reply_id: Int
        let read: Bool
    }

    struct MarkMentionReadBody: Encodable {
        let person_mention_id: Int
        let read: Bool
    }

    struct MarkPrivateMessageReadBody: Encodable {
        let private_message_id: Int
        let read: Bool
    }

    struct PrivateMessageReportBody: Encodable {
        let private_message_id: Int
        let reason: String
    }
}

extension LemmyV3Client {
    public func inbox(_ filter: InboxFilter, unreadOnly: Bool, cursor: String?) async throws -> Page<InboxItem> {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let page = PageNumber.current(cursor)
        var items: [URLQueryItem] = []
        items.add("page", page)
        items.add("limit", PageNumber.size)
        if unreadOnly { items.add("unread_only", "true") }
        var commentItems = items
        commentItems.add("sort", "New")

        // Lemmy 0.19 keeps three separate lists. "All" reads the same page of each and merges them.
        var found: [InboxItem] = []
        var anyFull = false
        if filter == .all || filter == .notifications || filter == .replies {
            let response: V3.GetRepliesResponse = try await http.get("user/replies", query: commentItems)
            found += response.replies.map(\.item)
            anyFull = anyFull || response.replies.count >= PageNumber.size
        }
        if filter == .all || filter == .notifications || filter == .mentions {
            let response: V3.GetMentionsResponse = try await http.get("user/mention", query: commentItems)
            found += response.mentions.map(\.item)
            anyFull = anyFull || response.mentions.count >= PageNumber.size
        }
        if filter == .all || filter == .messages {
            let response: V3.PrivateMessagesResponse = try await http.get("private_message/list", query: items)
            found += response.private_messages.map(\.item)
            anyFull = anyFull || response.private_messages.count >= PageNumber.size
        }
        found.sort { $0.published > $1.published }
        return Page(items: found, nextCursor: anyFull ? String(page + 1) : nil)
    }

    public func conversation(with personID: Int, cursor: String?) async throws -> Page<InboxItem> {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        // 0.19 can only filter by sender, which would hide your own side of the chat.
        // Read the whole message list instead and keep this person's messages, a few pages at a time.
        var page = PageNumber.current(cursor)
        var found: [InboxItem] = []
        for _ in 0..<5 {
            var items: [URLQueryItem] = []
            items.add("page", page)
            items.add("limit", 50)
            let response: V3.PrivateMessagesResponse = try await http.get("private_message/list", query: items)
            found += response.private_messages
                .filter { $0.creator.id == personID || $0.recipient.id == personID }
                .map(\.item)
            if response.private_messages.count < 50 { return Page(items: found, nextCursor: nil) }
            page += 1
            if !found.isEmpty { break }
        }
        return Page(items: found, nextCursor: String(page))
    }

    public func unreadCounts() async throws -> UnreadCounts {
        guard isAuthenticated else { return .zero }
        let response: V3.UnreadCountResponse = try await http.get("user/unread_count")
        let replies = response.replies ?? 0, mentions = response.mentions ?? 0, messages = response.private_messages ?? 0
        return UnreadCounts(total: replies + mentions + messages, replies: replies, mentions: mentions, messages: messages)
    }

    public func markRead(_ key: InboxReadKey, _ read: Bool) async throws {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        switch key {
        case let .reply(id):
            let _: IgnoredResponse = try await http.send(
                .post, "comment/mark_as_read", body: V3.MarkReplyReadBody(comment_reply_id: id, read: read))
        case let .mention(id):
            let _: IgnoredResponse = try await http.send(
                .post, "user/mention/mark_as_read", body: V3.MarkMentionReadBody(person_mention_id: id, read: read))
        case let .message(id):
            let _: IgnoredResponse = try await http.send(
                .post, "private_message/mark_as_read", body: V3.MarkPrivateMessageReadBody(private_message_id: id, read: read))
        case .notification:
            break // Lemmy 1.0 only.
        }
    }

    public func markAllRead() async throws {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let _: IgnoredResponse = try await http.send(.post, "user/mark_all_as_read", body: V3.EmptyBody())
    }

    public func sendMessage(to personID: Int, content: String) async throws -> PrivateMessage {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let response: V3.PrivateMessageResponse = try await http.send(
            .post, "private_message", body: V3.CreatePrivateMessageBody(content: content, recipient_id: personID))
        return response.private_message_view.model
    }

    public func editMessage(id: Int, content: String) async throws -> PrivateMessage {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let response: V3.PrivateMessageResponse = try await http.send(
            .put, "private_message", body: V3.EditPrivateMessageBody(private_message_id: id, content: content))
        return response.private_message_view.model
    }

    public func deleteMessage(id: Int, _ deleted: Bool) async throws -> PrivateMessage {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let response: V3.PrivateMessageResponse = try await http.send(
            .post, "private_message/delete", body: V3.DeletePrivateMessageBody(private_message_id: id, deleted: deleted))
        return response.private_message_view.model
    }

    public func report(messageID: Int, reason: String) async throws {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let _: IgnoredResponse = try await http.send(
            .post, "private_message/report", body: V3.PrivateMessageReportBody(private_message_id: messageID, reason: reason))
    }
}
