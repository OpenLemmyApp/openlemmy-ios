import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Running an instance")
struct AdminTests {
    private func body(_ request: FakeServer.Recorded) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
    }
    private func last(_ host: String) throws -> FakeServer.Recorded {
        try #require(FakeServer.requests(on: host).last)
    }
    private func v3(_ host: String, token: String? = "t") -> LemmyV3Client {
        LemmyV3Client(host: host, token: token, session: FakeServer.session)
    }
    private func v4(_ host: String, token: String? = "t") -> LemmyV4Client {
        LemmyV4Client(host: host, token: token, session: FakeServer.session)
    }

    private static let v3Application = #"""
        {"registration_application":{"id":7,"local_user_id":3,"answer":"I like cats","admin_id":null,
          "deny_reason":null,"published":"2026-12-01T10:00:00Z"},
         "creator_local_user":{"id":3,"person_id":9,"email":"a@example.org","email_verified":true,
          "accepted_application":false},
         "creator":{"id":9,"name":"newbie","actor_id":"https://here.test/u/newbie","local":true}}
        """#

    @Test func v3Applications() async throws {
        let host = "apps.v3.test"
        FakeServer.respond(on: host, json: Data(#"{"registration_applications":[\#(Self.v3Application)]}"#.utf8))
        let page = try await v3(host).registrationApplications(waitingOnly: true, cursor: nil)
        let app = try #require(page.items.first)
        #expect(app.id == 7)
        #expect(app.person.name == "newbie")
        #expect(app.email == "a@example.org")
        #expect(app.isEmailVerified)
        #expect(app.state == .waiting)
        #expect(app.answer == "I like cats")
        #expect(page.nextCursor == nil)
        let query = try #require(try last(host).url.query())
        #expect(query.contains("unread_only=true") && query.contains("page=1"))

        let denied = Self.v3Application
            .replacingOccurrences(of: #""admin_id":null"#, with: #""admin_id":1"#)
            .replacingOccurrences(of: #""deny_reason":null"#, with: #""deny_reason":"bot""#)
        FakeServer.respond(on: host, json: Data(#"{"registration_application":\#(denied)}"#.utf8))
        let decided = try await v3(host).decide(applicationID: 7, approve: false, denyReason: " bot ")
        #expect(decided.state == .denied(reason: "bot"))
        let request = try last(host)
        #expect(request.method == "PUT")
        #expect(request.url.path() == "/api/v3/admin/registration_application/approve")
        #expect(try body(request)["id"] as? Int == 7)
        #expect(try body(request)["approve"] as? Bool == false)
        #expect(try body(request)["deny_reason"] as? String == "bot")
    }

    @Test func v4Applications() async throws {
        let host = "apps.v4.test"
        FakeServer.respond(on: host, json: Data(#"""
            {"items":[{"registration_application":{"id":2,"local_user_id":3,"answer":"hi","admin_id":5,
                "deny_reason":null,"published_at":"2026-12-01T10:00:00Z"},
              "creator_local_user":{"id":3,"accepted_application":true},
              "creator":{"id":9,"name":"newbie"},"admin":{"id":5,"name":"boss"}}],"next_page":"N"}
            """#.utf8))
        let client = v4(host)
        let page = try await client.registrationApplications(waitingOnly: false, cursor: "C")
        #expect(page.items.first?.state == .approved)
        #expect(page.items.first?.decidedBy?.name == "boss")
        #expect(page.items.first?.email == nil)
        #expect(page.nextCursor == "N")
        let query = try #require(try last(host).url.query())
        #expect(query.contains("unread_only=false") && query.contains("page_cursor=C"))

        FakeServer.respond(on: host, json: Data(#"""
            {"registration_application":{"registration_application":{"id":2,"answer":"hi","admin_id":5,
              "published_at":"2026-12-01T10:00:00Z"},"creator_local_user":{"accepted_application":true},
              "creator":{"id":9,"name":"newbie"}}}
            """#.utf8))
        _ = try await client.decide(applicationID: 2, approve: true, denyReason: "ignored")
        #expect(try body(last(host))["deny_reason"] == nil, "a reason only goes with a denial")
    }

    @Test func adminCounts() async throws {
        let old = "admin-counts.v3.test", new = "admin-counts.v4.test"
        FakeServer.respond(on: new, json: Data(#"{"notification_count":0,"report_count":1,"registration_application_count":3}"#.utf8))
        #expect(try await v4(new).moderationCounts(asAdmin: true) == ModerationCounts(reports: 1, applications: 3))
        #expect(try await v4(new).moderationCounts() == ModerationCounts(reports: 1))

        // One answer serves both requests; each reads only its own fields.
        FakeServer.respond(on: old, json: Data(#"{"post_reports":1,"comment_reports":1,"private_message_reports":5,"registration_applications":4}"#.utf8))
        #expect(try await v3(old).moderationCounts(asAdmin: true) == ModerationCounts(reports: 2, applications: 4, messageReports: 5))
        #expect(FakeServer.requests(on: old).contains { $0.url.path() == "/api/v3/admin/registration_application/count" })
        let before = FakeServer.requests(on: old).count
        #expect(try await v3(old).moderationCounts() == ModerationCounts(reports: 2))
        #expect(FakeServer.requests(on: old).count == before + 1, "non-admins don't ask for applications")
    }

    @Test func instanceBans() async throws {
        let old = "site-ban.v3.test", new = "site-ban.v4.test"
        let end = Date(timeIntervalSince1970: 2_000_000_000)
        FakeServer.respond(on: old, json: Data("{}".utf8))
        FakeServer.respond(on: new, json: Data("{}".utf8))

        try await v3(old).setInstanceBan(InstanceBan(personID: 4, isBanned: true, reason: "spam", expires: end, includesContent: true))
        var sent = try body(last(old))
        #expect(try last(old).url.path() == "/api/v3/user/ban")
        #expect(sent["remove_data"] as? Bool == true)
        #expect(sent["expires"] as? Int == 2_000_000_000)
        try await v3(old).setInstanceBan(InstanceBan(personID: 4, isBanned: false, expires: end, includesContent: true))
        sent = try body(last(old))
        #expect(sent["remove_data"] == nil, "0.19 would remove their content while lifting the ban")
        #expect(sent["expires"] == nil)
        #expect(sent["reason"] == nil)

        try await v4(new).setInstanceBan(InstanceBan(personID: 4, isBanned: false, includesContent: true))
        sent = try body(last(new))
        #expect(try last(new).url.path() == "/api/v4/admin/ban")
        #expect(sent["remove_or_restore_data"] as? Bool == true, "1.0 brings their content back")
        #expect(sent["reason"] as? String == "")
    }

    @Test func bannedLists() async throws {
        let old = "banned.v3.test", new = "banned.v4.test"
        FakeServer.respond(on: old, json: Data(#"""
            {"banned":[{"person":{"id":4,"name":"troll","banned":true,"ban_expires":"2030-01-01T00:00:00Z"},
              "counts":{"post_count":1,"comment_count":2},"is_admin":false}]}
            """#.utf8))
        let first = try await v3(old).bannedPeople(cursor: nil)
        #expect(first.items.map(\.person.name) == ["troll"])
        #expect(first.items.first?.expires == ISO8601DateFormatter().date(from: "2030-01-01T00:00:00Z"))
        #expect(first.nextCursor == nil)

        FakeServer.respond(on: new, json: Data(#"""
            {"items":[{"local_user":{"id":1},"person":{"id":4,"name":"troll"},"banned":true,"ban_expires_at":null},
                      {"local_user":{"id":2},"person":{"id":5,"name":"fine"},"banned":false}],"next_page":"N"}
            """#.utf8))
        let page = try await v4(new).bannedPeople(cursor: nil)
        #expect(page.items.map(\.person.name) == ["troll"])
        #expect(page.items.first?.expires == nil)
        #expect(page.nextCursor == "N")
        #expect(try last(new).url.query()?.contains("banned_only=true") == true)
    }

    @Test func purges() async throws {
        let old = "purge.v3.test", new = "purge.v4.test"
        FakeServer.respond(on: old, json: Data(#"{"success":true}"#.utf8))
        FakeServer.respond(on: new, json: Data(#"{"success":true}"#.utf8))
        let cases: [(PurgeTarget, String, String)] = [
            (.person(1), "person", "person_id"), (.community(2), "community", "community_id"),
            (.post(3), "post", "post_id"), (.comment(4), "comment", "comment_id"),
        ]
        for (target, path, key) in cases {
            try await v4(new).purge(target, reason: " gone ")
            #expect(try last(new).url.path() == "/api/v4/admin/purge/\(path)")
            #expect(try body(last(new))[key] != nil)
            #expect(try body(last(new))["reason"] as? String == "gone")
        }
        try await v3(old).purge(.post(3), reason: "")
        #expect(try body(last(old))["reason"] == nil)
        #expect(try body(last(old))["post_id"] as? Int == 3)
        try await v4(new).purge(.post(3), reason: "")
        #expect(try body(last(new))["reason"] as? String == "", "1.0 requires the field")
    }

    @Test func v3MessageReports() async throws {
        let host = "pmreports.v3.test"
        FakeServer.respond(on: host, json: Data(#"""
            {"private_message_reports":[{"private_message_report":{"id":4,"creator_id":2,"private_message_id":8,
              "original_pm_text":"buy now","reason":"spam","resolved":false,"published":"2026-12-01T10:00:00Z"},
             "private_message":{"id":8,"content":"buy now!","creator_id":3,"recipient_id":2,"deleted":false,
              "published":"2026-12-01T09:00:00Z"},
             "private_message_creator":{"id":3,"name":"spammer","actor_id":"https://x.test/u/spammer","local":false,
              "banned":true},
             "creator":{"id":2,"name":"victim","actor_id":"https://here.test/u/victim","local":true},
             "resolver":null}]}
            """#.utf8))
        let page = try await v3(host).adminReports(about: .messages, unresolvedOnly: true, cursor: nil)
        let report = try #require(page.items.first)
        #expect(report.id == "message-4")
        #expect(report.reporter.name == "victim")
        #expect(report.reason == "spam")
        #expect(report.originalText == "buy now")
        #expect(report.isSenderBanned)
        guard case let .message(message) = report.subject else { Issue.record("not a message"); return }
        #expect(message.creator.name == "spammer")
        #expect(message.content == "buy now!")
        let query = try #require(try last(host).url.query())
        #expect(query.contains("unresolved_only=true"))
        #expect(try last(host).url.path() == "/api/v3/private_message/report/list")

        FakeServer.respond(on: host, json: Data(#"{"success":true}"#.utf8))
        try await v3(host).resolve(report, true)
        #expect(try last(host).method == "PUT")
        #expect(try last(host).url.path() == "/api/v3/private_message/report/resolve")
        #expect(try body(last(host))["report_id"] as? Int == 4)
        #expect(try body(last(host))["resolved"] as? Bool == true)

        try await v3(host).remove(communityID: 5, true, reason: " ")
        #expect(try last(host).url.path() == "/api/v3/community/remove")
        #expect(try body(last(host))["removed"] as? Bool == true)
        #expect(try body(last(host))["reason"] == nil)
        await #expect(throws: LemmyError.unsupported) {
            _ = try await v3(host).adminReports(about: .communities, unresolvedOnly: true, cursor: nil)
        }
    }

    @Test func v4AdminReports() async throws {
        let host = "adminreports.v4.test"
        FakeServer.respond(on: host, json: Data(#"""
            {"items":[
             {"type_":"post","post_report":{"id":1}},
             {"type_":"private_message","private_message_report":{"id":4,"creator_id":2,"private_message_id":8,
               "original_pm_text":"buy now","reason":"spam","resolved":true,"published_at":"2026-12-01T10:00:00Z"},
              "private_message":{"id":8,"content":"buy now!","creator_id":3,"recipient_id":2,
               "published_at":"2026-12-01T09:00:00Z"},
              "private_message_creator":{"id":3,"name":"spammer","ap_id":"https://x.test/u/spammer","local":false},
              "creator":{"id":2,"name":"victim","ap_id":"https://here.test/u/victim","local":true},
              "resolver":{"id":1,"name":"boss","ap_id":"https://here.test/u/boss","local":true},
              "creator_banned":true},
             {"type_":"community","community_report":{"id":6,"creator_id":2,"community_id":5,
               "original_community_name":"bad","original_community_title":"Bad place","reason":"hate",
               "resolved":false,"published_at":"2026-12-02T10:00:00Z"},
              "community":{"id":5,"name":"bad","title":"Bad place","ap_id":"https://here.test/c/bad","local":true,
               "removed":true},
              "creator":{"id":2,"name":"victim","ap_id":"https://here.test/u/victim","local":true}}
            ],"next_page":"abc"}
            """#.utf8))
        let page = try await v4(host).adminReports(about: .communities, unresolvedOnly: false, cursor: nil)
        #expect(page.items.map(\.id) == ["message-4", "community-6"])
        #expect(page.nextCursor == "abc")
        #expect(page.items[0].resolver?.name == "boss")
        #expect(page.items[0].isResolved)
        #expect(page.items[0].isSenderBanned)
        #expect(!page.items[1].isSenderBanned)
        #expect(page.items[1].originalText == "Bad place\n\nbad")
        guard case let .community(community) = page.items[1].subject else { Issue.record("not a community"); return }
        #expect(community.isRemoved)
        let query = try #require(try last(host).url.query())
        #expect(query.contains("type_=communities") && query.contains("show_community_rule_violations=true"))

        FakeServer.respond(on: host, json: Data(#"{"success":true}"#.utf8))
        try await v4(host).resolve(page.items[0], true)
        #expect(try last(host).url.path() == "/api/v4/private_message/report/resolve")
        try await v4(host).resolve(page.items[1], false)
        #expect(try last(host).url.path() == "/api/v4/community/report/resolve")
        #expect(try body(last(host))["report_id"] as? Int == 6)
        #expect(try body(last(host))["resolved"] as? Bool == false)

        try await v4(host).remove(communityID: 5, false, reason: " back ")
        #expect(try last(host).url.path() == "/api/v4/community/remove")
        #expect(try body(last(host))["removed"] as? Bool == false)
        #expect(try body(last(host))["reason"] as? String == "back")
    }

    @Test func guestsCannotAdminister() async {
        for client in [v3("guest-admin.v3.test", token: nil) as any LemmyClient, v4("guest-admin.v4.test", token: nil)] {
            await #expect(throws: LemmyError.notLoggedIn) {
                _ = try await client.registrationApplications(waitingOnly: true, cursor: nil)
            }
        }
    }
}
