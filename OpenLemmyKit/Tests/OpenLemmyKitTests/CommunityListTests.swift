import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Community directory", .serialized)
struct CommunityListTests {
    private func queryItems(_ request: FakeServer.Recorded) -> [URLQueryItem] {
        URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    }

    @Test func v3ListsCommunitiesByPageNumber() async throws {
        let host = "community-list.v3.test"
        FakeServer.respond(on: host, json: Data(#"""
        {"communities":[
          {"community":{"id":1,"name":"linux","title":"Linux","actor_id":"https://lemmy.ml/c/linux","nsfw":false,"local":false},
           "subscribed":"Subscribed","blocked":false,"banned_from_community":false,
           "counts":{"community_id":1,"subscribers":900,"posts":40,"comments":10,"users_active_month":70}},
          {"community":{"id":2,"name":"art","title":"Art","actor_id":"https://lemmy.world/c/art","nsfw":true,"local":true},
           "subscribed":"NotSubscribed","blocked":false,"banned_from_community":false,
           "counts":{"community_id":2,"subscribers":5,"posts":1,"comments":0,"users_active_month":2}}
        ]}
        """#.utf8))
        let client = LemmyV3Client(host: host, token: nil, session: FakeServer.session)

        let page = try await client.communities(.init(listing: .local, sort: .members, showNSFW: true, cursor: "3", limit: 2))

        #expect(page.items.map(\.id) == [1, 2])
        #expect(page.items[0].subscription == .subscribed)
        #expect(page.items[0].community.subscribers == 900)
        #expect(page.items[0].activeMonth == 70)
        #expect(page.items[1].community.isNSFW)
        #expect(page.nextCursor == "4")
        let request = try #require(FakeServer.requests(on: host).first)
        #expect(request.url.path().hasSuffix("/api/v3/community/list"))
        let items = queryItems(request)
        #expect(items.contains(URLQueryItem(name: "type_", value: "Local")))
        #expect(items.contains(URLQueryItem(name: "sort", value: "TopAll")))
        #expect(items.contains(URLQueryItem(name: "show_nsfw", value: "true")))
        #expect(items.contains(URLQueryItem(name: "page", value: "3")))
    }

    @Test func v3StopsAfterAShortPage() async throws {
        let host = "community-list-end.v3.test"
        FakeServer.respond(on: host, json: Data(#"{"communities":[]}"#.utf8))
        let client = LemmyV3Client(host: host, token: nil, session: FakeServer.session)

        let page = try await client.communities(.init(limit: 30))

        #expect(page.items.isEmpty)
        #expect(page.nextCursor == nil)
        let items = queryItems(try #require(FakeServer.requests(on: host).first))
        #expect(items.contains(URLQueryItem(name: "page", value: "1")))
        #expect(items.contains(URLQueryItem(name: "sort", value: "TopMonth")))
        #expect(items.contains(URLQueryItem(name: "show_nsfw", value: "false")))
    }

    @Test func v4ListsCommunitiesByCursor() async throws {
        let host = "community-list.v4.test"
        FakeServer.respond(on: host, json: Data(#"""
        {"items":[
          {"community":{"id":3,"name":"main","title":"main","ap_id":"https://enterprise.lemmy.ml/c/main",
                        "nsfw":false,"local":false,"subscribers":9,"posts":127,"users_active_month":81},
           "community_actions":{"follow_state":"pending"},"can_mod":false,"tags":[]}
        ],"next_page":"abc"}
        """#.utf8))
        let client = LemmyV4Client(host: host, token: "t", session: FakeServer.session)

        let page = try await client.communities(.init(sort: .new, cursor: "xyz"))

        #expect(page.items.first?.community.fullName == "main@enterprise.lemmy.ml")
        #expect(page.items.first?.subscription == .pending)
        #expect(page.items.first?.activeMonth == 81)
        #expect(page.items.first?.posts == 127)
        #expect(page.nextCursor == "abc")
        let request = try #require(FakeServer.requests(on: host).first)
        #expect(request.url.path().hasSuffix("/api/v4/community/list"))
        let items = queryItems(request)
        #expect(items.contains(URLQueryItem(name: "type_", value: "all")))
        #expect(items.contains(URLQueryItem(name: "sort", value: "new")))
        #expect(items.contains(URLQueryItem(name: "page_cursor", value: "xyz")))
    }

    @Test func v4StopsOnAnEmptyPage() async throws {
        let host = "community-list-end.v4.test"
        FakeServer.respond(on: host, json: Data(#"{"items":[],"next_page":"more"}"#.utf8))
        let client = LemmyV4Client(host: host, token: nil, session: FakeServer.session)

        let page = try await client.communities(.init())

        #expect(page.nextCursor == nil)
    }
}
