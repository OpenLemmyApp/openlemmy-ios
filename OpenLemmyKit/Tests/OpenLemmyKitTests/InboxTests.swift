import Foundation
import Testing
@testable import OpenLemmyKit

/// Replies, mentions and private messages on both API versions.
@Suite("Inbox")
struct InboxTests {
    private func body(_ request: FakeServer.Recorded) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
    }

    private func query(_ request: FakeServer.Recorded) -> [String: String] {
        let items = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
    }

    // MARK: v3

    /// One answer that holds all three v3 lists, so "All" can read them from one fake host.
    private static let v3Lists = """
    {
      "replies": [{
        "comment_reply": { "id": 11, "read": false, "published": "2026-12-13T10:00:00Z" },
        "comment": { "id": 101, "post_id": 5, "content": "A reply", "path": "0.100.101", "published": "2026-12-13T10:00:00Z" },
        "creator": { "id": 2, "name": "alice" },
        "post": { "id": 5, "name": "The post" },
        "community": { "id": 3, "name": "swift" },
        "recipient": { "id": 1, "name": "me" },
        "counts": { "score": 3 }
      }],
      "mentions": [{
        "person_mention": { "id": 22, "read": true, "published": "2026-12-13T09:00:00Z" },
        "comment": { "id": 102, "post_id": 6, "content": "Hey @me", "path": "0.102", "published": "2026-12-13T09:00:00Z" },
        "creator": { "id": 3, "name": "bob" },
        "post": { "id": 6, "name": "Other post" },
        "community": { "id": 3, "name": "swift" },
        "recipient": { "id": 1, "name": "me" }
      }],
      "private_messages": [{
        "private_message": { "id": 33, "content": "Hi there", "read": false, "published": "2026-12-13T11:00:00Z", "deleted": false },
        "creator": { "id": 2, "name": "alice" },
        "recipient": { "id": 1, "name": "me" }
      }]
    }
    """

    @Test func v3AllMergesTheThreeListsNewestFirst() async throws {
        let host = "inbox-all.v3.test"
        FakeServer.respond(on: host, json: Data(Self.v3Lists.utf8))
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)

        let page = try await client.inbox(.all, unreadOnly: true, cursor: nil)

        #expect(page.items.map(\.kind) == [.message, .reply, .mention])
        #expect(page.items.map(\.readKey) == [.message(33), .reply(11), .mention(22)])
        #expect(page.items.map(\.isRead) == [false, false, true])
        #expect(page.nextCursor == nil)
        if case let .comment(comment) = page.items[1].content {
            #expect(comment.content == "A reply")
            #expect(comment.context?.postTitle == "The post")
        } else {
            Issue.record("A reply should carry its comment")
        }

        let requests = FakeServer.requests(on: host)
        #expect(requests.map { $0.url.path() } == ["/api/v3/user/replies", "/api/v3/user/mention", "/api/v3/private_message/list"])
        #expect(requests.allSatisfy { query($0)["unread_only"] == "true" })
        #expect(query(requests[0])["sort"] == "New")
    }

    @Test func v3OneListOnly() async throws {
        let host = "inbox-messages.v3.test"
        FakeServer.respond(on: host, json: Data(Self.v3Lists.utf8))
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)

        let page = try await client.inbox(.messages, unreadOnly: false, cursor: "2")

        #expect(page.items.count == 1)
        #expect(page.items.first?.message?.content == "Hi there")
        let request = try #require(FakeServer.requests(on: host).first)
        #expect(FakeServer.requests(on: host).count == 1)
        #expect(query(request)["page"] == "2")
        #expect(query(request)["unread_only"] == nil)
    }

    @Test func v3ConversationKeepsBothSides() async throws {
        let host = "inbox-chat.v3.test"
        let json = """
        { "private_messages": [
          { "private_message": { "id": 1, "content": "from alice", "published": "2026-12-13T10:00:00Z" },
            "creator": { "id": 2, "name": "alice" }, "recipient": { "id": 1, "name": "me" } },
          { "private_message": { "id": 2, "content": "to alice", "published": "2026-12-13T10:01:00Z" },
            "creator": { "id": 1, "name": "me" }, "recipient": { "id": 2, "name": "alice" } },
          { "private_message": { "id": 3, "content": "from bob", "published": "2026-12-13T10:02:00Z" },
            "creator": { "id": 3, "name": "bob" }, "recipient": { "id": 1, "name": "me" } }
        ] }
        """
        FakeServer.respond(on: host, json: Data(json.utf8))
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)

        let page = try await client.conversation(with: 2, cursor: nil)

        #expect(page.items.compactMap { $0.message?.content } == ["from alice", "to alice"])
        #expect(page.nextCursor == nil)
    }

    @Test func v3MarkReadUsesTheRightEndpoint() async throws {
        let host = "inbox-read.v3.test"
        FakeServer.respond(on: host, json: Data("{}".utf8))
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)

        try await client.markRead(.reply(11), true)
        try await client.markRead(.mention(22), true)
        try await client.markRead(.message(33), false)
        try await client.markAllRead()

        let requests = FakeServer.requests(on: host)
        #expect(requests.map { $0.url.path() } == [
            "/api/v3/comment/mark_as_read", "/api/v3/user/mention/mark_as_read",
            "/api/v3/private_message/mark_as_read", "/api/v3/user/mark_all_as_read",
        ])
        #expect(try body(requests[0])["comment_reply_id"] as? Int == 11)
        #expect(try body(requests[1])["person_mention_id"] as? Int == 22)
        #expect(try body(requests[2])["private_message_id"] as? Int == 33)
        #expect(try body(requests[2])["read"] as? Bool == false)
    }

    @Test func v3UnreadCountsAddUp() async throws {
        let host = "inbox-count.v3.test"
        FakeServer.respond(on: host, json: Data(#"{"replies": 2, "mentions": 1, "private_messages": 4}"#.utf8))
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)

        let counts = try await client.unreadCounts()

        #expect(counts == UnreadCounts(total: 7, replies: 2, mentions: 1, messages: 4))
    }

    @Test func v3MessageWrites() async throws {
        let host = "inbox-write.v3.test"
        let view = """
        { "private_message_view": {
          "private_message": { "id": 9, "content": "Hello", "published": "2026-12-13T10:00:00Z" },
          "creator": { "id": 1, "name": "me" }, "recipient": { "id": 2, "name": "alice" } } }
        """
        FakeServer.respond(on: host, json: Data(view.utf8))
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)

        let sent = try await client.sendMessage(to: 2, content: "Hello")
        _ = try await client.editMessage(id: 9, content: "Hello!")
        _ = try await client.deleteMessage(id: 9, true)
        try await client.report(messageID: 9, reason: "Spam")

        #expect(sent.id == 9)
        #expect(sent.recipient.name == "alice")
        let requests = FakeServer.requests(on: host)
        #expect(requests.map(\.method) == ["POST", "PUT", "POST", "POST"])
        #expect(requests.map { $0.url.path() } == [
            "/api/v3/private_message", "/api/v3/private_message",
            "/api/v3/private_message/delete", "/api/v3/private_message/report",
        ])
        #expect(try body(requests[0])["recipient_id"] as? Int == 2)
        #expect(try body(requests[1])["content"] as? String == "Hello!")
        #expect(try body(requests[2])["deleted"] as? Bool == true)
        #expect(try body(requests[3])["reason"] as? String == "Spam")
    }

    // MARK: v4

    private static let v4Notifications = """
    { "items": [
      { "notification": { "id": 1, "read": false, "published_at": "2026-12-13T11:00:00Z", "kind": "reply", "recipient_id": 1, "creator_id": 2 },
        "data": { "type_": "comment",
          "comment": { "id": 101, "post_id": 5, "content": "A reply", "path": "0.101", "published_at": "2026-12-13T11:00:00Z", "score": 2 },
          "creator": { "id": 2, "name": "alice" },
          "post": { "id": 5, "name": "The post", "published_at": "2026-12-13T08:00:00Z" },
          "community": { "id": 3, "name": "swift" } } },
      { "notification": { "id": 2, "read": true, "published_at": "2026-12-13T10:00:00Z", "kind": "private_message", "recipient_id": 1, "creator_id": 2 },
        "data": { "type_": "private_message",
          "private_message": { "id": 33, "content": "Hi", "published_at": "2026-12-13T10:00:00Z", "deleted": false },
          "creator": { "id": 2, "name": "alice" }, "recipient": { "id": 1, "name": "me" } } },
      { "notification": { "id": 3, "read": false, "published_at": "2026-12-13T09:00:00Z", "kind": "mod_action", "recipient_id": 1, "creator_id": 4 },
        "data": { "type_": "mod_action",
          "modlog": { "id": 7, "kind": "mod_remove_comment", "reason": "Off topic", "is_revert": false, "published_at": "2026-12-13T09:00:00Z", "child_count": 0 },
          "target_comment": { "id": 101, "post_id": 5, "content": "x", "path": "0.101", "published_at": "2026-12-13T09:00:00Z" },
          "target_community": { "id": 3, "name": "swift" } } },
      { "notification": { "id": 4, "read": false, "published_at": "2026-12-13T08:00:00Z", "kind": "something_new", "recipient_id": 1, "creator_id": 4 },
        "data": { "type_": "something_new" } }
    ], "next_page": "abc" }
    """

    @Test func v4NotificationsDecodeEveryKind() async throws {
        let host = "inbox-all.v4.test"
        FakeServer.respond(on: host, json: Data(Self.v4Notifications.utf8))
        let client = LemmyV4Client(host: host, token: "t", session: FakeServer.session)

        let page = try await client.inbox(.all, unreadOnly: true, cursor: "xyz")

        // The unknown kind is skipped rather than failing the whole page.
        #expect(page.items.map(\.kind) == [.reply, .message, .modAction])
        #expect(page.items.map(\.readKey) == [.notification(1), .notification(2), .notification(3)])
        #expect(page.nextCursor == "abc")
        if case let .modAction(action) = page.items[2].content {
            #expect(action == ModAction(kind: "mod_remove_comment", reason: "Off topic", commentID: 101, communityName: "swift"))
        } else {
            Issue.record("Expected a moderator action")
        }

        let request = try #require(FakeServer.requests(on: host).first)
        #expect(request.url.path() == "/api/v4/account/notification/list")
        #expect(query(request)["type_"] == "all")
        #expect(query(request)["unread_only"] == "true")
        #expect(query(request)["page_cursor"] == "xyz")
    }

    @Test func v4Conversation() async throws {
        let host = "inbox-chat.v4.test"
        FakeServer.respond(on: host, json: Data(Self.v4Notifications.utf8))
        let client = LemmyV4Client(host: host, token: "t", session: FakeServer.session)

        _ = try await client.conversation(with: 2, cursor: nil)

        let request = try #require(FakeServer.requests(on: host).first)
        #expect(query(request)["type_"] == "private_message")
        #expect(query(request)["creator_id"] == "2")
    }

    @Test func v4ReadAndWrite() async throws {
        let host = "inbox-write.v4.test"
        let view = """
        { "private_message_view": {
          "private_message": { "id": 9, "content": "Hello", "published_at": "2026-12-13T10:00:00Z" },
          "creator": { "id": 1, "name": "me" }, "recipient": { "id": 2, "name": "alice" } },
          "notification_count": 5 }
        """
        FakeServer.respond(on: host, json: Data(view.utf8))
        let client = LemmyV4Client(host: host, token: "t", session: FakeServer.session)

        try await client.markRead(.notification(4), true)
        try await client.markRead(.message(9), true) // made on this device: nothing to send
        try await client.markAllRead()
        let counts = try await client.unreadCounts()
        _ = try await client.sendMessage(to: 2, content: "Hello")
        _ = try await client.deleteMessage(id: 9, true)
        try await client.report(messageID: 9, reason: "Spam")

        #expect(counts.total == 5)
        let requests = FakeServer.requests(on: host)
        #expect(requests.map { "\($0.method) \($0.url.path())" } == [
            "POST /api/v4/account/notification/mark_as_read",
            "POST /api/v4/account/notification/mark_as_read/all",
            "GET /api/v4/account/unread_counts",
            // Unread messages are counted from their own list, for the Messages tab.
            "GET /api/v4/account/notification/list",
            "POST /api/v4/private_message",
            "DELETE /api/v4/private_message",
            "POST /api/v4/private_message/report",
        ])
        #expect(try body(requests[0])["notification_id"] as? Int == 4)
        #expect(try body(requests[5])["private_message_id"] as? Int == 9)
        #expect(query(requests[3])["type_"] == "private_message")
        #expect(query(requests[3])["unread_only"] == "true")
    }

    // MARK: Shared

    @Test func conversationsGroupByPersonAndSkipDuplicates() {
        let me = Person(id: 1, name: "me")
        let alice = Person(id: 2, name: "alice")
        let bob = Person(id: 3, name: "bob")
        func item(_ id: Int, _ from: Person, _ to: Person, minute: Int, key: InboxReadKey? = nil, read: Bool = true) -> InboxItem {
            let message = PrivateMessage(id: id, content: "m\(id)", creator: from, recipient: to,
                                         published: Date(timeIntervalSince1970: Double(minute * 60)))
            return InboxItem(kind: .message, content: .message(message), isRead: read,
                             published: message.published, readKey: key ?? .message(id))
        }
        let items = [
            item(1, alice, me, minute: 1, read: false),
            item(2, me, alice, minute: 2),
            item(3, bob, me, minute: 3),
            item(2, me, alice, minute: 2, key: .notification(99)), // the same message again
        ]

        let conversations = Conversation.group(items, me: me.id)

        #expect(conversations.map(\.person.name) == ["bob", "alice"])
        #expect(conversations[1].messages.compactMap { $0.message?.id } == [2, 1])
        #expect(conversations[1].hasUnread)
        #expect(!conversations[0].hasUnread)
    }

    @Test func needSignIn() async throws {
        let client = LemmyV4Client(host: "guest.inbox.test", session: FakeServer.session)
        await #expect(throws: LemmyError.notLoggedIn) { _ = try await client.inbox(.all, unreadOnly: false, cursor: nil) }
        await #expect(throws: LemmyError.notLoggedIn) { _ = try await client.sendMessage(to: 1, content: "x") }
        #expect(try await client.unreadCounts() == .zero)
        #expect(FakeServer.requests(on: "guest.inbox.test").isEmpty)
    }
}
