import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Community page", .serialized)
struct CommunityTests {
    @Test func v3ReadsTheCommunityPage() async throws {
        let host = "community.v3.test"
        FakeServer.respond(on: host, json: Data(#"""
        {"community_view":{
            "community":{"id":7,"name":"linux","title":"Linux","description":"# Rules\n1. Be nice",
                         "actor_id":"https://lemmy.ml/c/linux","local":false,"nsfw":false,
                         "published":"2020-01-02T03:04:05.000000Z","posting_restricted_to_mods":false},
            "subscribed":"Subscribed","blocked":false,"banned_from_community":false,
            "counts":{"community_id":7,"subscribers":1200,"subscribers_local":300,"posts":50,"comments":900,
                      "users_active_day":4,"users_active_week":20,"users_active_month":80,"users_active_half_year":400}},
         "moderators":[{"community":{"id":7,"name":"linux","title":"Linux"},
                        "moderator":{"id":3,"name":"mod","actor_id":"https://lemmy.ml/u/mod","local":false}}],
         "discussion_languages":[]}
        """#.utf8))
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)

        let details = try await client.community(id: 7)

        #expect(details.community.name == "linux")
        #expect(details.community.subscribers == 1200)
        #expect(details.sidebar == "# Rules\n1. Be nice")
        #expect(details.stats == .init(subscribers: 1200, localSubscribers: 300, posts: 50, comments: 900,
                                       activeDay: 4, activeWeek: 20, activeMonth: 80, activeHalfYear: 400))
        #expect(details.created != nil)
        #expect(details.moderators.map(\.name) == ["mod"])
        #expect(details.subscription == .subscribed)
        #expect(!details.isBlocked && !details.isBanned)
        let request = try #require(FakeServer.requests(on: host).first)
        #expect(request.url.path().hasSuffix("/api/v3/community"))
        #expect(URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems == [URLQueryItem(name: "id", value: "7")])
    }

    @Test func v4ReadsTheCommunityPage() async throws {
        let host = "community.v4.test"
        FakeServer.respond(on: host, json: Data(#"""
        {"community_view":{
            "community":{"id":7,"name":"linux","title":"Linux","summary":"All about Linux","sidebar":"Be nice",
                         "ap_id":"https://lemmy.ml/c/linux","local":false,"nsfw":false,
                         "published_at":"2020-01-02T03:04:05.000000Z","posting_restricted_to_mods":true,
                         "subscribers":1200,"subscribers_local":300,"posts":50,"comments":900,
                         "users_active_day":4,"users_active_week":20,"users_active_month":80,"users_active_half_year":400},
            "community_actions":{"follow_state":"pending","blocked_at":"2026-01-01T00:00:00Z"},
            "can_mod":false,"tags":[]},
         "moderators":[{"community":{"id":7,"name":"linux"},"moderator":{"id":3,"name":"mod","local":false}}],
         "discussion_languages":[]}
        """#.utf8))
        let client = LemmyV4Client(host: host, token: "t", session: FakeServer.session)

        let details = try await client.community(id: 7)

        #expect(details.community.summary == "All about Linux")
        #expect(details.sidebar == "Be nice")
        #expect(details.stats.activeMonth == 80)
        #expect(details.stats.localSubscribers == 300)
        #expect(details.moderators.map(\.id) == [3])
        #expect(details.subscription == .pending)
        #expect(details.isBlocked)
        #expect(!details.isBanned)
        #expect(details.postingRestrictedToMods)
    }

    @Test func v4SearchesInsideACommunity() async throws {
        let host = "community-search.v4.test"
        FakeServer.respond(on: host, json: Data(#"{"comments":[],"posts":[],"communities":[],"persons":[]}"#.utf8))
        let client = LemmyV4Client(host: host, token: nil, session: FakeServer.session)

        _ = try await client.searchPosts("kernel", communityID: 7, limit: 20)

        let request = try #require(FakeServer.requests(on: host).first)
        let items = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.contains(URLQueryItem(name: "community_id", value: "7")))
        #expect(items.contains(URLQueryItem(name: "search_term", value: "kernel")))
    }

    @Test func v3SearchesInsideACommunity() async throws {
        let host = "community-search.v3.test"
        FakeServer.respond(on: host, json: Data(#"{"type_":"Posts","comments":[],"posts":[],"communities":[],"users":[]}"#.utf8))
        let client = LemmyV3Client(host: host, token: nil, session: FakeServer.session)

        _ = try await client.searchPosts("kernel", communityID: 7, limit: 20)

        let request = try #require(FakeServer.requests(on: host).first)
        let items = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.contains(URLQueryItem(name: "community_id", value: "7")))
        #expect(items.contains(URLQueryItem(name: "q", value: "kernel")))
    }
}
