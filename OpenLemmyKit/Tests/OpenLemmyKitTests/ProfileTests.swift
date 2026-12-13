import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Session")
struct SessionTests {
    @Test func apiSessionDoesNotCache() {
        let session = NetworkConfiguration.direct.makeSession()
        #expect(session.configuration.urlCache == nil)
        #expect(session.configuration.requestCachePolicy == .reloadIgnoringLocalCacheData)
    }
}

@Suite("Profiles")
struct ProfileTests {
    private let v3Person = #"""
    {"person_view":{"person":{"id":7,"name":"ann","display_name":"Ann","bio":"Hi **there**","banner":"https://x.test/b.png",
      "published":"2023-06-01T10:00:00Z","actor_id":"https://x.test/u/ann","local":true,"banned":false},
      "counts":{"person_id":7,"post_count":12,"comment_count":340},"is_admin":true},
     "posts":[],"comments":[],"moderates":[{"community":{"id":3,"name":"swift","title":"Swift","actor_id":"https://x.test/c/swift"},
      "moderator":{"id":7,"name":"ann"}}]}
    """#

    @Test func v3ProfileMaps() async throws {
        let host = "profile.v3.test"
        FakeServer.respond(on: host, json: Data(v3Person.utf8))
        let client = LemmyV3Client(host: host, session: FakeServer.session)

        let profile = try await client.personProfile(id: 7)

        #expect(profile.person.shownName == "Ann")
        #expect(profile.person.isAdmin)
        #expect(profile.bio == "Hi **there**")
        #expect(profile.bannerURL?.absoluteString == "https://x.test/b.png")
        #expect(profile.postCount == 12)
        #expect(profile.commentCount == 340)
        #expect(profile.joined != nil)
        #expect(profile.moderates.map(\.name) == ["swift"])
        let request = try #require(FakeServer.requests(on: host).first)
        #expect(request.url.path() == "/api/v3/user")
        #expect(request.url.query()?.contains("person_id=7") == true)
    }

    @Test func v3PagesByNumber() async throws {
        let host = "pages.v3.test"
        FakeServer.respond(on: host, json: Data(v3Person.utf8))
        let client = LemmyV3Client(host: host, session: FakeServer.session)

        let page = try await client.personPosts(id: 7, cursor: "3")

        #expect(page.items.isEmpty)
        #expect(page.nextCursor == nil, "a short page is the last one")
        let query = try #require(FakeServer.requests(on: host).first?.url.query())
        #expect(query.contains("page=3"))
        #expect(query.contains("sort=New"))
        #expect(PageNumber.next(after: 3, received: PageNumber.size) == "4")
        #expect(PageNumber.current(nil) == 1)
        #expect(PageNumber.current("garbage") == 1)
    }

    @Test func v3SaveProfileSendsOnlyNameAndBio() async throws {
        let host = "settings.v3.test"
        FakeServer.respond(on: host, json: Data(#"{"success":true}"#.utf8))
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)

        try await client.saveProfile(displayName: "Ann", bio: "")

        let request = try #require(FakeServer.requests(on: host).first)
        #expect(request.method == "PUT")
        #expect(request.url.path() == "/api/v3/user/save_user_settings")
        let body = try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
        #expect(Set(body.keys) == ["display_name", "bio"], "other settings are left alone")
        #expect(body["bio"] as? String == "")
    }

    @Test func v4ProfileImagesUseAccountEndpoints() async throws {
        let host = "avatar.v4.test"
        FakeServer.respond(on: host, json: Data(#"{"image_url":"https://avatar.v4.test/a.jpg","filename":"a.jpg"}"#.utf8))
        let client = LemmyV4Client(host: host, token: "t", session: FakeServer.session)

        try await client.setProfileImage(.banner, data: Data([1]), filename: "image.jpg", mimeType: "image/jpeg")
        try await client.removeProfileImage(.avatar)

        let requests = FakeServer.requests(on: host)
        #expect(requests.map(\.method) == ["POST", "DELETE"])
        #expect(requests.map { $0.url.path() } == ["/api/v4/account/banner", "/api/v4/account/avatar"])
    }

    @Test func v4SavedUsesAccountSaved() async throws {
        let host = "saved.v4.test"
        FakeServer.respond(on: host, json: Data(#"{"items":[],"next_page":null}"#.utf8))
        let client = LemmyV4Client(host: host, token: "t", session: FakeServer.session)

        _ = try await client.savedComments(cursor: nil)

        let request = try #require(FakeServer.requests(on: host).first)
        #expect(request.url.path() == "/api/v4/account/saved")
        #expect(request.url.query()?.contains("type_=comments") == true)
    }

    @Test func savedNeedsSignIn() async {
        let client = LemmyV3Client(host: "saved-guest.v3.test", session: FakeServer.session)
        await #expect(throws: LemmyError.notLoggedIn) { try await client.savedPosts(cursor: nil) }
    }
}

@Suite("Community search")
struct CommunitySearchTests {
    private func community(_ name: String, _ host: String) -> Community {
        Community(id: name.hashValue ^ host.hashValue, name: name, title: name, actorID: URL(string: "https://\(host)/c/\(name)"))
    }

    @Test(arguments: ["test@lemmy.ml", "!test@lemmy.ml", "c/test@lemmy.ml", " test@Lemmy.ML "])
    func addressesAreSplit(_ raw: String) {
        let term = CommunitySearchTerm(raw)
        #expect(term.query == "test")
        #expect(term.host == "lemmy.ml")
    }

    @Test func plainWordsStayAsTyped() {
        let term = CommunitySearchTerm("swift programming")
        #expect(term.query == "swift programming")
        #expect(term.host == nil)
        #expect(CommunitySearchTerm("me@home").host == nil, "a host needs a dot")
    }

    @Test func addressLooksUpTheCommunityWhenSearchMissedIt() async throws {
        let other = community("linuxphones", "lemmy.ml")
        let exact = community("linux", "lemmy.ml")
        var asked: [String] = []
        let results = try await CommunitySearchTerm("linux@lemmy.ml").addingExactMatch(to: [other]) { address in
            asked.append(address)
            return exact
        }
        #expect(asked == ["linux@lemmy.ml"])
        #expect(results.map(\.name) == ["linux", "linuxphones"])

        let unchanged = try await CommunitySearchTerm("linux@lemmy.ml").addingExactMatch(to: [other]) { _ in
            throw LemmyError.http(status: 404)
        }
        #expect(unchanged.map(\.name) == ["linuxphones"], "an unknown community leaves the results alone")

        let noLookup = try await CommunitySearchTerm("linux").addingExactMatch(to: [other]) { _ in
            Issue.record("plain words are not looked up"); return exact
        }
        #expect(noLookup.count == 1)
    }

    @Test func exactMatchesComeFirst() {
        let results = [
            community("latestagecapitalism", "lemmy.world"),
            community("test", "lemmy.ca"),
            community("test", "lemmy.ml"),
        ]
        #expect(CommunitySearchTerm("test@lemmy.ml").ranked(results).first?.host == "lemmy.ml")
        #expect(CommunitySearchTerm("test").ranked(results).map(\.host) == ["lemmy.ca", "lemmy.ml", "lemmy.world"])
    }
}
