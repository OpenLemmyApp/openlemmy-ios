import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Signed-in devices")
struct LoginSessionTests {
    /// A token as Lemmy makes it, issued at 2026-12-13T08:47:51Z.
    private let token = Self.token(#"{"sub":"1","iss":"a.test","iat":1797151671}"#)

    private static func token(_ claims: String) -> String {
        let payload = Data(claims.utf8).base64EncodedString()
            .replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
        return "e30.\(payload).c2ln"
    }

    private func date(_ text: String) throws -> Date { try #require(LemmyJSON.parseDate(text)) }

    @Test func listsOnBothVersions() async throws {
        let v3 = LemmyV3Client(host: "logins.v3.test", token: token, session: FakeServer.session)
        let v4 = LemmyV4Client(host: "logins.v4.test", token: token, session: FakeServer.session)
        func rows(_ key: String) -> String {
            """
            [{"user_id":1,"\(key)":"2026-11-01T10:00:00Z","ip":"203.0.113.5","user_agent":"Jerboa"},
             {"user_id":1,"\(key)":"2026-12-13T08:47:51.084027Z","ip":"203.0.113.9","user_agent":"OpenLemmy/0.1 (iOS)"},
             {"user_id":1,"\(key)":"2026-12-14T10:00:00Z"}]
            """
        }
        FakeServer.respond(on: "logins.v3.test", json: Data(rows("published").utf8))
        FakeServer.respond(on: "logins.v4.test", json: Data(#"{"logins":\#(rows("published_at"))}"#.utf8))
        let cases: [(any LemmyClient, String, String)] = [
            (v3, "logins.v3.test", "/api/v3/user/list_logins"),
            (v4, "logins.v4.test", "/api/v4/account/login/list"),
        ]
        for (client, host, path) in cases {
            let logins = try await client.logins()
            #expect(logins.map(\.ip) == [nil, "203.0.113.9", "203.0.113.5"])
            #expect(logins.map(\.isCurrent) == [false, true, false])
            #expect(logins[0].userAgent == nil)
            let request = try #require(FakeServer.requests(on: host).first)
            #expect(request.method == "GET")
            #expect(request.url.path() == path)
        }
    }

    @Test func marksNothingWhenUnsure() throws {
        let now = LoginSession.Raw(date: try date("2026-12-13T08:47:51.5Z"), ip: nil, userAgent: nil)
        let close = LoginSession.Raw(date: try date("2026-12-13T08:47:53Z"), ip: nil, userAgent: nil)
        let far = LoginSession.Raw(date: try date("2026-12-13T08:50:00Z"), ip: nil, userAgent: nil)
        #expect(LoginSession.list([now, far], token: token).map(\.isCurrent) == [false, true])
        #expect(LoginSession.list([now, close], token: token).allSatisfy { !$0.isCurrent })
        #expect(LoginSession.list([far], token: token).allSatisfy { !$0.isCurrent })
        #expect(LoginSession.list([now], token: "not a token").allSatisfy { !$0.isCurrent })
        #expect(LoginSession.list([now], token: nil).allSatisfy { !$0.isCurrent })
    }

    @Test func readsIssueDate() throws {
        #expect(LoginSession.issueDate(of: token) == (try date("2026-12-13T08:47:51Z")))
        #expect(LoginSession.issueDate(of: "a.b") == nil)
        #expect(LoginSession.issueDate(of: "a.!!.c") == nil)
        #expect(LoginSession.issueDate(of: Self.token(#"{"sub":"1"}"#)) == nil)
    }

    @Test(arguments: [
        ("OpenLemmy/0.1 (iOS)", "OpenLemmy", "iOS"),
        ("Jerboa", "Jerboa", nil),
        ("Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:133.0) Gecko/20100101 Firefox/133.0", "Firefox", "Windows"),
        ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36 Edg/131.0.0.0", "Edge", "Windows"),
        ("Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36", "Chrome", "Android"),
        ("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Safari/605.1.15", "Safari", "Mac"),
        ("Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148", "Browser", "iPhone"),
        ("/odd", "/odd", nil),
    ] as [(String, String, String?)])
    func namesUserAgents(_ text: String, _ name: String, _ system: String?) {
        let summary = UserAgentSummary(text)
        #expect(summary?.name == name)
        #expect(summary?.system == system)
    }

    @Test func noUserAgent() {
        #expect(UserAgentSummary(nil) == nil)
        #expect(UserAgentSummary("  ") == nil)
    }
}
