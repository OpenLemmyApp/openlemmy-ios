import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Password reset")
struct PasswordResetTests {
    private static let code = "0b8f6a52-3c1d-4e7f-9a10-5d2c7b9e4f31"

    private func clients(_ name: String) -> [(client: any LemmyClient, host: String, base: String)] {
        let v3 = "\(name).v3.test", v4 = "\(name).v4.test"
        return [
            (LemmyV3Client(host: v3, session: FakeServer.session), v3, "/api/v3/user/"),
            (LemmyV4Client(host: v4, session: FakeServer.session), v4, "/api/v4/account/auth/"),
        ]
    }

    @Test func asksForTheEmail() async throws {
        for (client, host, base) in clients("pr-ask") {
            FakeServer.respond(on: host, json: Data(#"{"success":true}"#.utf8))
            try await client.requestPasswordReset(email: "a@b.test")
            let request = try #require(FakeServer.requests(on: host).first)
            #expect(request.method == "POST")
            #expect(request.url.path() == base + "password_reset")
            let sent = try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: String])
            #expect(sent == ["email": "a@b.test"])
        }
    }

    @Test func setsTheNewPassword() async throws {
        for (client, host, base) in clients("pr-set") {
            FakeServer.respond(on: host, json: Data(#"{"success":true}"#.utf8))
            try await client.resetPassword(code: Self.code, to: "correct horse")
            let request = try #require(FakeServer.requests(on: host).first)
            #expect(request.method == "POST")
            #expect(request.url.path() == base + "password_change")
            let sent = try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: String])
            #expect(sent == ["token": Self.code, "password": "correct horse", "password_verify": "correct horse"])
        }
    }

    @Test func reportsUsedCodes() async throws {
        for (client, host, _) in clients("pr-used") {
            FakeServer.respond(on: host, status: 400, json: Data(#"{"error":"token_not_found"}"#.utf8))
            await #expect(throws: LemmyError.self) { try await client.resetPassword(code: Self.code, to: "correct horse") }
        }
    }

    @Test func readsLinks() {
        let code = Self.code
        let link = PasswordResetLink("https://Lemmy.World/password_change/\(code)")
        #expect(link?.host == "lemmy.world")
        #expect(link?.code == code)
        #expect(PasswordResetLink("  \(code.uppercased())\n")?.code == code)
        #expect(PasswordResetLink(code)?.host == nil)
        let mail = "Hi abc,\nopen <a href=\"https://a.test/password_change/\(code)\">this</a> to reset."
        #expect(PasswordResetLink(mail)?.host == "a.test")
        #expect(PasswordResetLink("https://a.test/verify_email/\(code)") == nil)
        #expect(PasswordResetLink("https://a.test/password_change/123") == nil)
        #expect(PasswordResetLink("") == nil)
    }
}
