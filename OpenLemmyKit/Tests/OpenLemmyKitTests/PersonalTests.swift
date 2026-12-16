import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Notes, notifications and invites")
struct PersonalTests {
    private func body(_ request: FakeServer.Recorded) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
    }
    private func client(_ host: String, _ json: String) -> LemmyV4Client {
        FakeServer.respond(on: host, json: Data(json.utf8))
        return LemmyV4Client(host: host, token: "t", session: FakeServer.session)
    }

    @Test func savesAndDeletesNotes() async throws {
        let host = "note.v4.test"
        let client = client(host, #"{"person_view":{"person":{"id":7,"name":"a"},"person_actions":{"note":"met at FOSDEM"}}}"#)
        #expect(try await client.setNote("  met at FOSDEM \n", personID: 7) == "met at FOSDEM")
        let request = try #require(FakeServer.requests(on: host).first)
        #expect(request.method == "POST")
        #expect(request.url.path() == "/api/v4/person/note")
        #expect(try body(request)["note"] as? String == "met at FOSDEM")
        #expect(try body(request)["person_id"] as? Int == 7)

        FakeServer.respond(on: host, json: Data(#"{"person_view":{"person":{"id":7,"name":"a"},"person_actions":{}}}"#.utf8))
        #expect(try await client.setNote("  ", personID: 7) == nil)
        #expect(try body(try #require(FakeServer.requests(on: host).last))["note"] as? String == "")
    }

    @Test func readsNotesAndModes() throws {
        let person = #"{"id":7,"name":"a"}"#, community = #"{"id":3,"name":"c"}"#
        let post = try LemmyJSON.decoder.decode(V4.PostView.self, from: Data("""
        {"post":{"id":1,"name":"t","published_at":"2026-12-01T00:00:00Z"},"creator":\(person),"community":\(community),
         "person_actions":{"note":"n"},"post_actions":{"notifications":"mute"}}
        """.utf8)).model
        #expect(post.creator.note == "n")
        #expect(post.notifications == .mute)

        let comment = try LemmyJSON.decoder.decode(V4.CommentView.self, from: Data("""
        {"comment":{"id":1,"post_id":1,"content":"x","path":"0.1","published_at":"2026-12-01T00:00:00Z"},
         "creator":\(person),"person_actions":{"note":"n"}}
        """.utf8)).model
        #expect(comment.creator.note == "n")

        func mode(_ actions: String) throws -> CommunityNotifications {
            try LemmyJSON.decoder.decode(V4.CommunityDetailsResponse.self, from: Data(
                #"{"community_view":{"community":\#(community),"community_actions":\#(actions)}}"#.utf8)).details.notifications
        }
        #expect(try mode(#"{"notifications":"all_posts"}"#) == .allPosts)
        #expect(try mode(#"{"notifications":"something_new"}"#) == .repliesAndMentions)
        #expect(try mode("null") == .repliesAndMentions)
    }

    @Test func setsNotifications() async throws {
        let host = "notify.v4.test"
        let client = client(host, #"{"success":true}"#)
        try await client.setNotifications(.allComments, postID: 5)
        try await client.setNotifications(.allPostsAndComments, communityID: 6)
        let requests = FakeServer.requests(on: host)
        #expect(requests.map(\.method) == ["PUT", "PUT"])
        #expect(requests.map { $0.url.path() } == ["/api/v4/post/notifications", "/api/v4/community/notifications"])
        #expect(try body(requests[0])["mode"] as? String == "all_comments")
        #expect(try body(requests[0])["post_id"] as? Int == 5)
        #expect(try body(requests[1])["mode"] as? String == "all_posts_and_comments")
        #expect(try body(requests[1])["community_id"] as? Int == 6)
    }

    @Test func invites() async throws {
        let host = "invite.v4.test"
        let row = #"{"id":1,"token":"aB3","max_uses":5,"uses_count":2,"expires_at":"2026-12-20T00:00:00Z","published_at":"2026-12-16T00:00:00Z"}"#
        let client = client(host, #"{"invite":\#(row)}"#)
        let expires = try #require(LemmyJSON.parseDate("2026-12-20T00:00:00Z"))
        let invite = try await client.createInvite(maxUses: 5, expires: expires)
        #expect(invite.uses == 2)
        #expect(invite.link(host: host)?.absoluteString == "https://\(host)/signup?token=aB3")
        #expect(!invite.isExpired(at: expires.addingTimeInterval(-1)))
        #expect(invite.isExpired(at: expires.addingTimeInterval(1)))

        _ = try await client.createInvite(maxUses: nil, expires: nil)
        FakeServer.respond(on: host, json: Data(#"{"items":[\#(row)],"next_page":null}"#.utf8))
        #expect(try await client.invites(cursor: nil).items == [invite])
        try await client.revokeInvite("aB3")

        let requests = FakeServer.requests(on: host)
        #expect(try body(requests[0])["expires_at"] as? String == "2026-12-20T00:00:00Z")
        #expect(try body(requests[0])["max_uses"] as? Int == 5)
        #expect(try body(requests[1]).isEmpty)
        #expect(requests[2].url.path() == "/api/v4/account/invite/list")
        #expect(requests[3].method == "DELETE")
        #expect(try body(requests[3])["token"] as? String == "aB3")
    }

    @Test func notOnV3() async {
        let client = LemmyV3Client(host: "personal.v3.test", token: "t", session: FakeServer.session)
        #expect(!client.hasPersonNotes && !client.hasInvites && !client.hasNotificationSettings)
        await #expect(throws: LemmyError.unsupported) { try await client.invites(cursor: nil) }
    }
}
