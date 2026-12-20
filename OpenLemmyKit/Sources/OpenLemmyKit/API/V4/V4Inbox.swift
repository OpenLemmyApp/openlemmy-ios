import Foundation

// Inbox wire types for Lemmy API v4: one notification list covers replies, mentions,
// private messages, subscriptions and moderator actions.

extension V4 {
    struct Notification: Decodable {
        let id: Int
        let read: Bool?
        let published_at: Date
        let kind: String
    }

    struct PrivateMessage: Decodable {
        let id: Int
        let content: String
        let deleted: Bool?
        let published_at: Date
        let updated_at: Date?
        let ap_id: String?
    }

    struct PrivateMessageView: Decodable {
        let private_message: PrivateMessage
        let creator: Person
        let recipient: Person

        var model: OpenLemmyKit.PrivateMessage {
            .init(
                id: private_message.id, content: private_message.content, creator: creator.model,
                recipient: recipient.model, published: private_message.published_at,
                updated: private_message.updated_at, isDeleted: private_message.deleted ?? false,
                apID: private_message.ap_id.nonEmptyURL
            )
        }
    }

    struct PrivateMessageResponse: Decodable { let private_message_view: PrivateMessageView }

    /// Only the parts of a modlog entry the inbox shows; the rest varies by action.
    struct ModlogView: Decodable {
        struct Modlog: Decodable {
            let kind: String
            let is_revert: Bool?
            let reason: String?
        }
        struct IDRef: Decodable { let id: Int }
        struct CommunityRef: Decodable { let name: String }

        let modlog: Modlog
        let target_post: IDRef?
        let target_comment: IDRef?
        let target_community: CommunityRef?

        var model: ModAction {
            ModAction(
                kind: modlog.kind, isRevert: modlog.is_revert ?? false, reason: modlog.reason.nilIfBlank, postID: target_post?.id,
                commentID: target_comment?.id, communityName: target_community?.name
            )
        }
    }

    struct NotificationView: Decodable {
        enum Keys: String, CodingKey { case notification, data }
        enum DataKeys: String, CodingKey { case type_ }

        let notification: Notification
        let content: InboxContent?

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: Keys.self)
            notification = try container.decode(Notification.self, forKey: .notification)
            // `data` is the view itself with a `type_` field added, so decode it in place.
            let data = try container.superDecoder(forKey: .data)
            let type = try data.container(keyedBy: DataKeys.self).decode(String.self, forKey: .type_)
            switch type {
            case "comment": content = .comment(try CommentView(from: data).model)
            case "post": content = .post(try PostView(from: data).model)
            case "private_message": content = .message(try PrivateMessageView(from: data).model)
            case "mod_action": content = .modAction(try ModlogView(from: data).model)
            default: content = nil // A kind added after this app was built.
            }
        }

        var item: InboxItem? {
            guard let content else { return nil }
            let kind: InboxKind
            switch notification.kind {
            case "reply": kind = .reply
            case "mention": kind = .mention
            case "private_message": kind = .message
            case "mod_action": kind = .modAction
            default: kind = .subscribed
            }
            return InboxItem(
                kind: kind, content: content, isRead: notification.read ?? false,
                published: notification.published_at, readKey: .notification(notification.id)
            )
        }
    }

    struct UnreadCountsResponse: Decodable { let notification_count: Int? }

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

    struct MarkNotificationReadBody: Encodable {
        let notification_id: Int
        let read: Bool
    }

    struct PrivateMessageReportBody: Encodable {
        let private_message_id: Int
        let reason: String
    }
}

extension InboxFilter {
    var v4: String {
        switch self {
        case .all, .notifications: "all"
        case .replies: "reply"
        case .mentions: "mention"
        case .messages: "private_message"
        }
    }
}

extension LemmyV4Client {
    private func notifications(_ items: [URLQueryItem]) async throws -> Page<InboxItem> {
        let response: V4.Paged<V4.NotificationView> = try await http.get("account/notification/list", query: items)
        return Page(items: response.items.compactMap(\.item), nextCursor: response.next_page)
    }

    public func inbox(_ filter: InboxFilter, unreadOnly: Bool, cursor: String?) async throws -> Page<InboxItem> {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        var items: [URLQueryItem] = []
        items.add("type_", filter.v4)
        if unreadOnly { items.add("unread_only", "true") }
        items.add("limit", PageNumber.size)
        guard filter == .notifications else {
            items.add("page_cursor", cursor)
            return try await notifications(items)
        }
        // Lemmy 1.0 has no "everything but messages" list: read the full list and leave the
        // messages out, a few pages at a time so a run of messages doesn't give an empty page.
        var next = cursor
        var found: [InboxItem] = []
        for _ in 0..<5 {
            var paged = items
            paged.add("page_cursor", next)
            let page = try await notifications(paged)
            found += page.items.filter { $0.kind != .message }
            next = page.nextCursor
            if next == nil || !found.isEmpty { break }
        }
        return Page(items: found, nextCursor: next)
    }

    public func conversation(with personID: Int, cursor: String?) async throws -> Page<InboxItem> {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        // With the message type, the server returns both sides of the chat for this person.
        var items: [URLQueryItem] = []
        items.add("type_", InboxFilter.messages.v4)
        items.add("creator_id", personID)
        items.add("page_cursor", cursor)
        items.add("limit", 50)
        return try await notifications(items)
    }

    public func unreadCounts() async throws -> UnreadCounts {
        guard isAuthenticated else { return .zero }
        let response: V4.UnreadCountsResponse = try await http.get("account/unread_counts")
        // 1.0 gives one total. The unread messages are counted from their own list (up to 50),
        // so messages and other notifications can have badges of their own.
        var items: [URLQueryItem] = []
        items.add("type_", InboxFilter.messages.v4)
        items.add("unread_only", "true")
        items.add("limit", 50)
        let messages = (try? await notifications(items).items.count) ?? 0
        return UnreadCounts(total: max(response.notification_count ?? 0, messages), messages: messages)
    }

    public func markRead(_ key: InboxReadKey, _ read: Bool) async throws {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        // Items made on this device (a message you just sent) have no notification to mark.
        guard case let .notification(id) = key else { return }
        let _: IgnoredResponse = try await http.send(
            .post, "account/notification/mark_as_read", body: V4.MarkNotificationReadBody(notification_id: id, read: read))
    }

    public func markAllRead() async throws {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let _: IgnoredResponse = try await http.send(.post, "account/notification/mark_as_read/all", body: V4.EmptyBody())
    }

    public func sendMessage(to personID: Int, content: String) async throws -> PrivateMessage {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let response: V4.PrivateMessageResponse = try await http.send(
            .post, "private_message", body: V4.CreatePrivateMessageBody(content: content, recipient_id: personID))
        return response.private_message_view.model
    }

    public func editMessage(id: Int, content: String) async throws -> PrivateMessage {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let response: V4.PrivateMessageResponse = try await http.send(
            .put, "private_message", body: V4.EditPrivateMessageBody(private_message_id: id, content: content))
        return response.private_message_view.model
    }

    public func deleteMessage(id: Int, _ deleted: Bool) async throws -> PrivateMessage {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let response: V4.PrivateMessageResponse = try await http.send(
            .delete, "private_message", body: V4.DeletePrivateMessageBody(private_message_id: id, deleted: deleted))
        return response.private_message_view.model
    }

    public func report(messageID: Int, reason: String) async throws {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let _: IgnoredResponse = try await http.send(
            .post, "private_message/report", body: V4.PrivateMessageReportBody(private_message_id: messageID, reason: reason))
    }
}
