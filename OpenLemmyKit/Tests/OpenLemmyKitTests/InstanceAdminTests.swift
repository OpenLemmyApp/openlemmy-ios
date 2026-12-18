import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Federation, admins and media")
struct InstanceAdminTests {
    private func body(_ request: FakeServer.Recorded) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
    }
    private func last(_ host: String) throws -> FakeServer.Recorded {
        try #require(FakeServer.requests(on: host).last)
    }
    private func v3(_ host: String) -> LemmyV3Client { LemmyV3Client(host: host, token: "t", session: FakeServer.session) }
    private func v4(_ host: String) -> LemmyV4Client { LemmyV4Client(host: host, token: "t", session: FakeServer.session) }

    @Test func cleansDomains() {
        #expect(InstanceDomain.clean(" Lemmy.World ") == "lemmy.world")
        #expect(InstanceDomain.clean("https://lemmy.world/c/memes") == "lemmy.world")
        #expect(InstanceDomain.clean("lemmy.world/") == "lemmy.world")
        #expect(InstanceDomain.clean("localhost") == nil)
        #expect(InstanceDomain.clean("bad domain.org") == nil)
        #expect(InstanceDomain.clean("") == nil)
    }

    @Test func v4Federation() async throws {
        let host = "fed.v4.test"
        FakeServer.respond(on: host, json: Data(#"{"success":true}"#.utf8))
        let end = Date(timeIntervalSince1970: 2_000_000_000)
        try await v4(host).setInstanceBlocked("HTTPS://Spam.example/", true, reason: " spam ", expires: end)
        var sent = try body(last(host))
        #expect(try last(host).url.path() == "/api/v4/admin/instance/block")
        #expect(sent["instance"] as? String == "spam.example")
        #expect(sent["block"] as? Bool == true)
        #expect(sent["reason"] as? String == "spam")
        #expect(sent["expires_at"] as? Int == 2_000_000_000)
        try await v4(host).setInstanceBlocked("spam.example", false, reason: "", expires: end)
        #expect(try body(last(host))["expires_at"] == nil, "no end when lifting")
        try await v4(host).setInstanceAllowed("friend.example", true, reason: "ok")
        sent = try body(last(host))
        #expect(try last(host).url.path() == "/api/v4/admin/instance/allow")
        #expect(sent["allow"] as? Bool == true && sent["instance"] as? String == "friend.example")
        await #expect(throws: LemmyError.invalidInstance("nope")) {
            try await v4(host).setInstanceAllowed("nope", true, reason: "")
        }
    }

    @Test func v3FederationReplacesTheList() async throws {
        let host = "fed.v3.test"
        FakeServer.respond(on: host, json: Data(#"""
            {"federated_instances":{"linked":[],"allowed":[],"blocked":[{"id":1,"domain":"old.example"}]}}
            """#.utf8))
        try await v3(host).setInstanceBlocked("new.example", true, reason: "", expires: nil)
        var sent = try body(last(host))
        #expect(try last(host).method == "PUT")
        #expect(sent["blocked_instances"] as? [String] == ["old.example", "new.example"])
        #expect(sent["allowed_instances"] == nil)
        try await v3(host).setInstanceBlocked("old.example", false, reason: "", expires: nil)
        sent = try body(last(host))
        #expect(sent["blocked_instances"] as? [String] == [])
        let before = FakeServer.requests(on: host).count
        try await v3(host).setInstanceBlocked("old.example", true, reason: "", expires: nil)
        #expect(FakeServer.requests(on: host).count == before + 1, "already blocked: only the list is read")
    }

    @Test func admins() async throws {
        let old = "admins.v3.test", new = "admins.v4.test"
        FakeServer.respond(on: old, json: Data(#"{"admins":[{"person":{"id":1,"name":"boss","actor_id":"https://x.test/u/boss","local":true}}]}"#.utf8))
        FakeServer.respond(on: new, json: Data(#"{"admins":[{"person":{"id":2,"name":"chief","ap_id":"https://y.test/u/chief","local":true}}]}"#.utf8))
        #expect(try await v3(old).admins().map(\.name) == ["boss"])
        let list = try await v4(new).admins()
        #expect(list.map(\.name) == ["chief"] && list[0].isAdmin)
        try await v4(new).setAdmin(personID: 9, true)
        #expect(try last(new).url.path() == "/api/v4/admin/add")
        #expect(try body(last(new))["person_id"] as? Int == 9)
        #expect(try body(last(new))["added"] as? Bool == true)
        try await v3(old).setAdmin(personID: 9, false)
        #expect(try last(old).url.path() == "/api/v3/admin/add")
        #expect(try body(last(old))["added"] as? Bool == false)
    }

    @Test func media() async throws {
        let old = "media.v3.test", new = "media.v4.test"
        FakeServer.respond(on: new, json: Data(#"""
            {"items":[{"local_image":{"pictrs_alias":"abc.png","published_at":"2026-12-01T10:00:00Z"},
              "person":{"id":3,"name":"uploader","ap_id":"https://media.v4.test/u/uploader","local":true}},
             {"local_image":{"pictrs_alias":"../evil","published_at":"2026-12-01T10:00:00Z"},
              "person":{"id":3,"name":"uploader","ap_id":"https://media.v4.test/u/uploader","local":true}}],
             "next_page":"n2"}
            """#.utf8))
        let page = try await v4(new).allMedia(cursor: nil)
        #expect(page.items.map(\.id) == ["abc.png"], "unsafe names are dropped")
        #expect(page.items[0].uploader.name == "uploader")
        #expect(page.nextCursor == "n2")
        #expect(try last(new).url.path() == "/api/v4/image/list")
        FakeServer.respond(on: new, json: Data(#"{"success":true}"#.utf8))
        try await v4(new).deleteMedia(page.items[0])
        #expect(try last(new).method == "DELETE")
        #expect(try last(new).url.path() == "/api/v4/image")
        #expect(try body(last(new))["filename"] as? String == "abc.png")

        FakeServer.respond(on: old, json: Data(#"""
            {"images":[{"local_image":{"pictrs_alias":"x.jpg","pictrs_delete_token":"tok","published":"2026-12-01T10:00:00Z"},
              "person":{"id":4,"name":"u","actor_id":"https://media.v3.test/u/u","local":true}}]}
            """#.utf8))
        let oldPage = try await v3(old).allMedia(cursor: nil)
        #expect(oldPage.items.first?.upload.image.deleteToken == "tok")
        #expect(oldPage.nextCursor == nil)
        #expect(try last(old).url.path() == "/api/v3/admin/list_all_media")
    }
}
