import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Instance settings")
struct SiteSettingsTests {
    private func body(_ request: FakeServer.Recorded) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
    }
    private func last(_ host: String) throws -> FakeServer.Recorded {
        try #require(FakeServer.requests(on: host).last)
    }
    private func v3(_ host: String) -> LemmyV3Client { LemmyV3Client(host: host, token: "t", session: FakeServer.session) }
    private func v4(_ host: String) -> LemmyV4Client { LemmyV4Client(host: host, token: "t", session: FakeServer.session) }

    @Test func readsAndSavesOnlyChanges() async throws {
        let host = "site.v4.test"
        FakeServer.respond(on: host, json: Data(#"""
            {"site_view":{"site":{"name":"Here","summary":"A place","sidebar":"Rules","icon":"https://here.test/i.png",
              "content_warning":null},
             "local_site":{"registration_mode":"require_application","nsfw_content_disallowed":true,
              "email_verification_required":false,"application_question":"Why?","legal_information":"",
              "application_email_admins":true,"reports_email_admins":false,"community_creation_admin_only":false,
              "private_instance":false}},"version":"1.0.0"}
            """#.utf8))
        let old = try await v4(host).siteSettings()
        #expect(old.name == "Here" && old.summary == "A place" && old.sidebar == "Rules")
        #expect(old.registrationMode == .requireApplication)
        #expect(!old.allowsNSFW)
        #expect(old.emailsAdminsAboutApplications)
        #expect(old.iconURL?.absoluteString == "https://here.test/i.png")

        var new = old
        new.summary = "  A nicer place "
        new.registrationMode = .closed
        new.allowsNSFW = true
        new.sidebar = "Rules "
        FakeServer.respond(on: host, json: Data("{}".utf8))
        try await v4(host).save(new, from: old)
        let sent = try body(last(host))
        #expect(try last(host).method == "PUT")
        #expect(try last(host).url.path() == "/api/v4/site")
        #expect(sent["summary"] as? String == "A nicer place")
        #expect(sent["registration_mode"] as? String == "closed")
        #expect(sent["nsfw_content_disallowed"] as? Bool == false)
        #expect(sent["sidebar"] == nil, "only trailing space changed")
        #expect(sent.count == 3)

        let before = FakeServer.requests(on: host).count
        try await v4(host).save(old, from: old)
        #expect(FakeServer.requests(on: host).count == before, "nothing to send")
    }

    @Test func v3Names() {
        let old = SiteSettings(name: "Old", registrationMode: .open, allowsNSFW: false)
        var new = old
        new.summary = "Hi"
        new.registrationMode = .requireApplication
        new.allowsNSFW = true
        new.emailVerificationRequired = true
        let body = new.changes(from: old, version: .v3)
        #expect(body["description"] == .string("Hi"))
        #expect(body["registration_mode"] == .string("RequireApplication"))
        #expect(body["enable_nsfw"] == .bool(true))
        #expect(body["require_email_verification"] == .bool(true))
        new.registrationMode = .requireInvitation
        #expect(new.changes(from: old, version: .v3)["registration_mode"] == nil, "0.19 has no invitations")
    }

    @Test func siteImages() async throws {
        let old = "siteimg.v3.test", new = "siteimg.v4.test"
        FakeServer.respond(on: new, json: Data("{}".utf8))
        try await v4(new).removeSiteImage(.banner)
        #expect(try last(new).method == "DELETE")
        #expect(try last(new).url.path() == "/api/v4/site/banner")
        FakeServer.respond(on: old, json: Data("{}".utf8))
        try await v3(old).removeSiteImage(.icon)
        #expect(try last(old).url.path() == "/api/v3/site")
        #expect(try body(last(old))["icon"] as? String == "")
    }

    @Test func taglines() async throws {
        let old = "tag.v3.test", new = "tag.v4.test"
        FakeServer.respond(on: old, json: Data(#"""
            {"site_view":{"site":{"name":"x"}},"taglines":[{"id":1,"content":"Hello"},{"id":2,"content":"Bye"}]}
            """#.utf8))
        #expect(try await v3(old).taglines().map(\.content) == ["Hello", "Bye"])
        try await v3(old).editTagline(id: 2, content: " Ciao ")
        #expect(try body(last(old))["taglines"] as? [String] == ["Hello", "Ciao"])
        try await v3(old).deleteTagline(id: 1)
        #expect(try body(last(old))["taglines"] as? [String] == ["Bye"])
        try await v3(old).addTagline("New")
        #expect(try body(last(old))["taglines"] as? [String] == ["Hello", "Bye", "New"])

        FakeServer.respond(on: new, json: Data(#"{"items":[{"id":3,"content":"Hi"}],"next_page":null,"tagline":{"id":3,"content":"Hi"}}"#.utf8))
        #expect(try await v4(new).taglines() == [Tagline(id: 3, content: "Hi")])
        try await v4(new).addTagline(" Yo ")
        #expect(try last(new).method == "POST")
        #expect(try body(last(new))["content"] as? String == "Yo")
        try await v4(new).editTagline(id: 3, content: "Hey")
        #expect(try last(new).method == "PUT")
        #expect(try body(last(new))["id"] as? Int == 3)
        try await v4(new).deleteTagline(id: 3)
        #expect(try last(new).method == "DELETE")
        #expect(try last(new).url.path() == "/api/v4/admin/tagline")
    }

    @Test func emojis() async throws {
        let old = "emoji.v3.test", new = "emoji.v4.test"
        let reply = Data(#"""
            {"custom_emoji":{"custom_emoji":{"id":4,"shortcode":"party_cat","image_url":"https://here.test/p.gif",
              "alt_text":"A cat","category":"cats"},"keywords":[{"keyword":"cat"}]}}
            """#.utf8)
        FakeServer.respond(on: old, json: reply)
        FakeServer.respond(on: new, json: reply)
        let draft = CustomEmojiDraft(
            shortcode: ":Party Cat!:", imageURL: URL(string: "https://here.test/p.gif")!, altText: " A cat ",
            category: "cats", keywords: ["Cat", "cat", " ", "party"])
        let made = try await v4(new).createEmoji(draft)
        #expect(made.id == 4 && made.keywords == ["cat"])
        var sent = try body(last(new))
        #expect(sent["shortcode"] as? String == "partycat")
        #expect(sent["alt_text"] as? String == "A cat")
        #expect(sent["keywords"] as? [String] == ["cat", "party"])

        _ = try await v3(old).editEmoji(id: 4, draft)
        sent = try body(last(old))
        #expect(try last(old).method == "PUT")
        #expect(sent["shortcode"] == nil, "0.19 can't rename")
        #expect(sent["id"] as? Int == 4)
        _ = try await v4(new).editEmoji(id: 4, draft)
        #expect(try body(last(new))["shortcode"] as? String == "partycat")

        try await v3(old).deleteEmoji(id: 4)
        #expect(try last(old).url.path() == "/api/v3/custom_emoji/delete")
        try await v4(new).deleteEmoji(id: 4)
        #expect(try last(new).method == "DELETE")
        #expect(try last(new).url.path() == "/api/v4/custom_emoji")
    }
}
