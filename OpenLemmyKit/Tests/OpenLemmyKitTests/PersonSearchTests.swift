import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Person search", .serialized)
struct PersonSearchTests {
    @Test(arguments: [
        ("arif", "arif", nil),
        ("@arif@lemmy.world", "arif", "lemmy.world"),
        ("u/arif@Lemmy.World", "arif", "lemmy.world"),
        ("/u/arif", "arif", nil),
        ("  arif@lemmy.zip ", "arif", "lemmy.zip"),
    ] as [(String, String, String?)])
    func termIsParsed(_ typed: String, _ name: String, _ host: String?) {
        let term = PersonSearchTerm(typed)
        #expect(term.name == name)
        #expect(term.host == host)
        #expect(term.handle == host.map { "@\(name)@\($0)" })
    }

    @Test func v3FindsAnAddressTheSearchMissed() async throws {
        let host = "people.v3.test"
        // One body answers every request here: the search finds nobody, the address lookup finds them.
        FakeServer.respond(on: host, json: Data(#"""
        {"type_":"Users","comments":[],"posts":[],"communities":[],"users":[],
         "person_view":{"person":{"id":9,"name":"arif","actor_id":"https://lemmy.world/u/arif","local":false},
                        "counts":{"post_count":0,"comment_count":0}}}
        """#.utf8))
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)

        let found = try await client.searchPeople("@arif@lemmy.world", limit: 10)

        #expect(found.map(\.id) == [9])
        let requests = FakeServer.requests(on: host)
        let search = try #require(requests.first)
        let items = URLComponents(url: search.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.contains(URLQueryItem(name: "q", value: "arif")))
        #expect(items.contains(URLQueryItem(name: "type_", value: "Users")))
        #expect(requests.dropFirst().first?.url.path().hasSuffix("/api/v3/user") == true)
    }

    @Test func v4PutsTheResolvedPersonFirst() async throws {
        let host = "people.v4.test"
        FakeServer.respond(on: host, json: Data(#"""
        {"comments":[],"posts":[],"communities":[],"multi_communities":[],
         "persons":[{"person":{"id":2,"name":"arifx","ap_id":"https://lemmy.zip/u/arifx","local":true},"is_admin":false,"banned":false}],
         "resolve":{"type_":"person","person":{"id":9,"name":"arif","ap_id":"https://lemmy.world/u/arif","local":false},"is_admin":false,"banned":false}}
        """#.utf8))
        let client = LemmyV4Client(host: host, token: "t", session: FakeServer.session)

        let found = try await client.searchPeople("arif@lemmy.world", limit: 10)

        #expect(found.map(\.id) == [9, 2])
        let request = try #require(FakeServer.requests(on: host).first)
        let items = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.contains(URLQueryItem(name: "search_term", value: "@arif@lemmy.world")))
        #expect(items.contains(URLQueryItem(name: "type_", value: "users")))
    }
}
