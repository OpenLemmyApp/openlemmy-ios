import Foundation
import Testing
@testable import OpenLemmyKit

/// Report and block: what App Review expects every app with user content to offer.
@Suite("Report and block")
struct SafetyTests {
    private func body(_ request: FakeServer.Recorded) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
    }

    @Test func v3Endpoints() async throws {
        let host = "safety.v3.test"
        FakeServer.respond(on: host, json: Data("{}".utf8))
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)

        try await client.report(postID: 5, reason: "Spam")
        try await client.report(commentID: 6, reason: "Harassment")
        try await client.block(personID: 7, true)
        try await client.block(communityID: 8, true)

        let requests = FakeServer.requests(on: host)
        #expect(requests.map(\.method) == ["POST", "POST", "POST", "POST"])
        #expect(requests.map { $0.url.path() } == [
            "/api/v3/post/report", "/api/v3/comment/report", "/api/v3/user/block", "/api/v3/community/block",
        ])
        #expect(try body(requests[0])["post_id"] as? Int == 5)
        #expect(try body(requests[0])["reason"] as? String == "Spam")
        #expect(try body(requests[1])["comment_id"] as? Int == 6)
        #expect(try body(requests[2])["person_id"] as? Int == 7)
        #expect(try body(requests[2])["block"] as? Bool == true)
        #expect(try body(requests[3])["community_id"] as? Int == 8)
    }

    @Test func v4Endpoints() async throws {
        let host = "safety.v4.test"
        FakeServer.respond(on: host, json: Data("{}".utf8))
        let client = LemmyV4Client(host: host, token: "t", session: FakeServer.session)

        try await client.report(postID: 5, reason: "Spam")
        try await client.report(commentID: 6, reason: "Spam")
        try await client.block(personID: 7, false)
        try await client.block(communityID: 8, true)

        let requests = FakeServer.requests(on: host)
        #expect(requests.map { $0.url.path() } == [
            "/api/v4/post/report", "/api/v4/comment/report", "/api/v4/account/block/person", "/api/v4/account/block/community",
        ])
        #expect(try body(requests[2])["block"] as? Bool == false)
    }

    @Test func needSignIn() async {
        let client = LemmyV3Client(host: "guest.safety.test", session: FakeServer.session)
        await #expect(throws: LemmyError.notLoggedIn) { try await client.report(postID: 1, reason: "Spam") }
        await #expect(throws: LemmyError.notLoggedIn) { try await client.block(personID: 1, true) }
        #expect(FakeServer.requests(on: "guest.safety.test").isEmpty)
    }
}
