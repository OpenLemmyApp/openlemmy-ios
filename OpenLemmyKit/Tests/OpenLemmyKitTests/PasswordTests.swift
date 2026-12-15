import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Change password")
struct PasswordTests {
    private let reply = Data(#"{"jwt":"fresh","registration_created":false,"verify_email_sent":false}"#.utf8)

    private func body(_ request: FakeServer.Recorded) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
    }

    @Test func v3SendsBothPasswordsAndReturnsTheNewToken() async throws {
        let host = "password.v3.test"
        FakeServer.respond(on: host, json: reply)
        let client = LemmyV3Client(host: host, token: "old", session: FakeServer.session)

        let token = try await client.changePassword(from: " old pass ", to: "new password")

        #expect(token == "fresh")
        let request = try #require(FakeServer.requests(on: host).first)
        #expect(request.method == "PUT")
        #expect(request.url.path() == "/api/v3/user/change_password")
        #expect(request.url.query() == nil)
        let sent = try body(request)
        #expect(Set(sent.keys) == ["old_password", "new_password", "new_password_verify"])
        // Spaces are part of a password.
        #expect(sent["old_password"] as? String == " old pass ")
        #expect(sent["new_password"] as? String == "new password")
        #expect(sent["new_password_verify"] as? String == "new password")
    }

    @Test func v4AsksToStaySignedIn() async throws {
        let host = "password.v4.test"
        FakeServer.respond(on: host, json: reply)
        let client = LemmyV4Client(host: host, token: "old", session: FakeServer.session)

        let token = try await client.changePassword(from: "old password", to: "new password")

        #expect(token == "fresh")
        let request = try #require(FakeServer.requests(on: host).first)
        #expect(request.method == "PUT")
        #expect(request.url.path() == "/api/v4/account/auth/change_password")
        #expect(try body(request)["stay_logged_in"] as? Bool == true)
    }

    @Test func wrongCurrentPassword() async throws {
        let host = "password-wrong.v3.test"
        FakeServer.respond(on: host, status: 401, json: Data(#"{"error":"incorrect_login"}"#.utf8))
        let client = LemmyV3Client(host: host, token: "old", session: FakeServer.session)
        let error = await #expect(throws: LemmyError.self) {
            try await client.changePassword(from: "wrong", to: "new password")
        }
        #expect(error?.code == "incorrect_login")
    }

    @Test func needsSignIn() async {
        let host = "password-guest.test"
        let client = LemmyV4Client(host: host, session: FakeServer.session)
        await #expect(throws: LemmyError.notLoggedIn) {
            try await client.changePassword(from: "old password", to: "new password")
        }
        #expect(FakeServer.requests(on: host).isEmpty)
    }

    @Test func length() {
        #expect(!PasswordRules.isValidLength(String(repeating: "a", count: 9)))
        #expect(PasswordRules.isValidLength(String(repeating: "a", count: 10)))
        #expect(PasswordRules.isValidLength(String(repeating: "a", count: 60)))
        #expect(!PasswordRules.isValidLength(String(repeating: "a", count: 61)))
        // One visible emoji, seven scalars: counted the way the server does.
        #expect(PasswordRules.isValidLength("👨‍👩‍👧‍👦abc"))
    }
}
