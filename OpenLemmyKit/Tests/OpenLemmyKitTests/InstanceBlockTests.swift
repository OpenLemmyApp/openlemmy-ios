import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Blocking an instance")
struct InstanceBlockTests {
    private let person = #"{"id":1,"name":"me"}"#

    @Test func blocks() async throws {
        let v3 = LemmyV3Client(host: "ib.v3.test", token: "t", session: FakeServer.session)
        let v4 = LemmyV4Client(host: "ib.v4.test", token: "t", session: FakeServer.session)
        let cases: [(any LemmyClient, String, [String])] = [
            (v3, "ib.v3.test", ["/api/v3/site/block"]),
            (v4, "ib.v4.test", ["/api/v4/account/block/instance/communities", "/api/v4/account/block/instance/persons"]),
        ]
        for (client, host, paths) in cases {
            FakeServer.respond(on: host, json: Data("{}".utf8))
            try await client.block(instanceID: 9, true)
            try await client.block(instanceID: 9, false)
            let requests = FakeServer.requests(on: host)
            #expect(requests.map { $0.url.path() } == paths + paths)
            #expect(requests.allSatisfy { $0.method == "POST" })
            let sent = try requests.map {
                try #require(try JSONSerialization.jsonObject(with: $0.body) as? [String: Any])
            }
            #expect(sent.allSatisfy { $0["instance_id"] as? Int == 9 })
            #expect(sent.map { $0["block"] as? Bool } == paths.map { _ in true } + paths.map { _ in false })
        }
    }

    @Test func needsSignIn() async {
        let guest = LemmyV3Client(host: "ib.guest.test", session: FakeServer.session)
        await #expect(throws: LemmyError.notLoggedIn) { try await guest.block(instanceID: 1, true) }
        #expect(FakeServer.requests(on: "ib.guest.test").isEmpty)
    }

    @Test func readsV3List() throws {
        let json = """
        {"local_user_view":{"person":\(person)},
         "instance_blocks":[{"person":\(person),"instance":{"id":9,"domain":"a.test","published":"2026-01-01T00:00:00Z"},"site":null}]}
        """
        let me = try LemmyJSON.decoder.decode(V3.GetSiteResponse.MyUserInfo.self, from: Data(json.utf8)).model
        #expect(me.blockedInstances == [.init(id: 9, host: "a.test", on: .v3)])
    }

    @Test func mergesV4Lists() throws {
        let json = """
        {"local_user_view":{"person":\(person)},
         "instance_communities_blocks":[{"id":9,"domain":"a.test"},{"id":10,"domain":"b.test"}],
         "instance_persons_blocks":[{"id":9,"domain":"a.test"},{"id":11,"domain":"c.test"}]}
        """
        let me = try LemmyJSON.decoder.decode(V4.MyUserInfo.self, from: Data(json.utf8)).model
        #expect(me.blockedInstances.map(\.host) == ["a.test", "b.test", "c.test"])
        #expect(me.blockedInstances.map(\.hidesCommunities) == [true, true, false])
        #expect(me.blockedInstances.map(\.hidesPeople) == [true, false, true])
    }

    @Test func hidesWhatTheServerHides() {
        let there = Community(id: 5, name: "c", title: "c", instanceID: 9)
        let joined = Community(id: 6, name: "j", title: "j", instanceID: 9)
        let elsewhere = Community(id: 7, name: "e", title: "e", instanceID: 1)
        let unknown = Community(id: 8, name: "u", title: "u")
        let writer = Person(id: 2, name: "w", instanceID: 9)
        var me = MyUser(person: Person(id: 1, name: "me"), follows: [joined])

        me.blockedInstances = [.init(id: 9, host: "a.test", on: .v3)]
        #expect(me.instanceBlock(hiding: there) != nil)
        #expect(me.instanceBlock(hiding: joined) != nil)
        #expect(me.instanceBlock(hiding: elsewhere) == nil)
        #expect(me.instanceBlock(hiding: unknown) == nil)
        #expect(!me.hides(writer))

        me.blockedInstances = [.init(id: 9, host: "a.test", on: .v4)]
        #expect(me.instanceBlock(hiding: there) != nil)
        #expect(me.instanceBlock(hiding: joined) == nil)
        #expect(me.hides(writer))
    }

    /// Real answers carry the instance of people and communities.
    @Test func readsInstanceIDs() async throws {
        let url = try #require(Bundle.module.url(forResource: "v3_comments", withExtension: "json", subdirectory: "Fixtures"))
        FakeServer.respond(on: "ib.ids.test", json: try Data(contentsOf: url))
        let client = LemmyV3Client(host: "ib.ids.test", session: FakeServer.session)
        let comments = try await client.comments(CommentQuery(postID: 1))
        #expect(!comments.isEmpty)
        #expect(comments.allSatisfy { $0.creator.instanceID != nil })
    }
}
