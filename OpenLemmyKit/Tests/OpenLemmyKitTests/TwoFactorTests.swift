import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Two-factor")
struct TwoFactorTests {
    private let link = "otpauth://totp/Lemmy%20Test:me?secret=JBSWY3DPEHPK3PXPJB&issuer=Lemmy%20Test"

    private func clients(_ name: String) -> [(any LemmyClient, host: String, generate: String, set: String)] {
        let v3 = "\(name).v3.test", v4 = "\(name).v4.test"
        return [
            (LemmyV3Client(host: v3, token: "t", session: FakeServer.session), v3,
             "/api/v3/user/totp/generate", "/api/v3/user/totp/update"),
            (LemmyV4Client(host: v4, token: "t", session: FakeServer.session), v4,
             "/api/v4/account/auth/totp/generate", "/api/v4/account/auth/totp/edit"),
        ]
    }

    @Test func startsSetup() async throws {
        for (client, host, path, _) in clients("totp-start") {
            FakeServer.respond(on: host, json: try JSONEncoder().encode(["totp_secret_url": link]))
            let setup = try await client.startTwoFactorSetup()
            #expect(setup.key == "JBSWY3DPEHPK3PXPJB")
            #expect(setup.groupedKey == "JBSW Y3DP EHPK 3PXP JB")
            #expect(setup.url.absoluteString == link)
            let request = try #require(FakeServer.requests(on: host).first)
            #expect(request.method == "POST")
            #expect(request.url.path() == path)
        }
    }

    @Test func turnsOnAndOff() async throws {
        for enabled in [true, false] {
            for (client, host, _, path) in clients("totp-set-\(enabled)") {
                FakeServer.respond(on: host, json: Data(#"{"enabled":\#(enabled)}"#.utf8))
                #expect(try await client.setTwoFactor(enabled, code: "012345") == enabled)
                let request = try #require(FakeServer.requests(on: host).first)
                #expect(request.method == "POST")
                #expect(request.url.path() == path)
                let sent = try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
                // Text, so a leading zero stays.
                #expect(sent["totp_token"] as? String == "012345")
                #expect(sent["enabled"] as? Bool == enabled)
            }
        }
    }

    @Test func wrongCode() async throws {
        for (client, host, _, _) in clients("totp-wrong") {
            FakeServer.respond(on: host, status: 400, json: Data(#"{"error":"incorrect_totp_token"}"#.utf8))
            let error = await #expect(throws: LemmyError.self) { try await client.setTwoFactor(true, code: "000000") }
            #expect(error?.code == "incorrect_totp_token")
        }
    }

    @Test func refusesOtherLinks() async throws {
        #expect(TwoFactorSetup(link: "https://example.com/totp?secret=ABC") == nil)
        #expect(TwoFactorSetup(link: "tel:123") == nil)
        #expect(TwoFactorSetup(link: "otpauth://hotp/a?secret=ABC") == nil)
        #expect(TwoFactorSetup(link: "otpauth://totp/a?issuer=b") == nil)
        for (client, host, _, _) in clients("totp-bad") {
            FakeServer.respond(on: host, json: Data(#"{"totp_secret_url":"https://example.com/?secret=A"}"#.utf8))
            await #expect(throws: LemmyError.decoding("totp_secret_url")) { try await client.startTwoFactorSetup() }
        }
    }

    @Test func cleansCodes() {
        #expect(TwoFactorCode.digits(in: " 012 345 ") == "012345")
        #expect(TwoFactorCode.digits(in: "012-345") == "012345")
        #expect(TwoFactorCode.digits(in: "01234") == nil)
        #expect(TwoFactorCode.digits(in: "0123456") == nil)
        #expect(TwoFactorCode.digits(in: "01234a") == nil)
    }
}
