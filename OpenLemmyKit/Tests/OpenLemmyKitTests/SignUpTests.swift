import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Sign up")
struct SignUpTests {
    private func clients(_ name: String) -> [(any LemmyClient, host: String)] {
        let v3 = "\(name).v3.test", v4 = "\(name).v4.test"
        return [
            (LemmyV3Client(host: v3, session: FakeServer.session), v3),
            (LemmyV4Client(host: v4, session: FakeServer.session), v4),
        ]
    }

    @Test func sendsWhatWasFilledIn() async throws {
        let paths = ["/api/v3/user/register", "/api/v4/account/auth/register"]
        for ((client, host), path) in zip(clients("su-full"), paths) {
            FakeServer.respond(on: host, json: Data(#"{"registration_created":true,"verify_email_sent":true}"#.utf8))
            let result = try await client.signUp(SignUpForm(
                username: "quiet_harbor_482", password: "correct horse", email: "a@b.test",
                answer: "Hello", captchaID: "id", captchaAnswer: "AbC", showNSFW: true))
            #expect(result == LoginResult(token: nil, registrationCreated: true, verifyEmailSent: true))
            let request = try #require(FakeServer.requests(on: host).first)
            #expect(request.method == "POST")
            #expect(request.url.path() == path)
            let sent = try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
            #expect(sent["username"] as? String == "quiet_harbor_482")
            #expect(sent["password"] as? String == "correct horse")
            #expect(sent["password_verify"] as? String == "correct horse")
            #expect(sent["email"] as? String == "a@b.test")
            #expect(sent["answer"] as? String == "Hello")
            #expect(sent["captcha_uuid"] as? String == "id")
            #expect(sent["captcha_answer"] as? String == "AbC")
            #expect(sent["show_nsfw"] as? Bool == true)
        }
    }

    /// An empty email would count as an address, and the honeypot field marks bots.
    @Test func leavesOutWhatIsEmpty() async throws {
        for (client, host) in clients("su-bare") {
            FakeServer.respond(on: host, json: Data(#"{"jwt":"new","registration_created":false,"verify_email_sent":false}"#.utf8))
            let result = try await client.signUp(SignUpForm(username: "abc", password: "0123456789", email: " ", answer: ""))
            #expect(result.token == "new")
            let request = try #require(FakeServer.requests(on: host).first)
            let sent = try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
            #expect(Set(sent.keys).subtracting(["stay_logged_in"]) == ["username", "password", "password_verify"])
        }
    }

    @Test func readsCaptcha() async throws {
        let paths = ["/api/v3/user/get_captcha", "/api/v4/account/auth/get_captcha"]
        for ((client, host), path) in zip(clients("su-captcha"), paths) {
            FakeServer.respond(on: host, json: Data(#"{"ok":{"png":"AQI=","wav":"AwQ","uuid":"u"}}"#.utf8))
            let captcha = try #require(try await client.captcha())
            #expect(captcha.id == "u")
            #expect(captcha.png == Data([1, 2]))
            // Servers leave out the padding here.
            #expect(captcha.wav == Data([3, 4]))
            #expect(FakeServer.requests(on: host).first?.url.path() == path)
        }
        for (client, host) in clients("su-nocaptcha") {
            FakeServer.respond(on: host, json: Data("{}".utf8))
            #expect(try await client.captcha() == nil)
        }
    }

    @Test func looksUpNames() async throws {
        for (client, host) in clients("su-taken") {
            FakeServer.respond(on: host, json: Data(#"{"person_view":{"person":{"id":1,"name":"abc"}}}"#.utf8))
            #expect(await client.isUsernameTaken("abc"))
            #expect(FakeServer.requests(on: host).first?.url.query() == "username=abc")
        }
        for (client, host) in clients("su-free") {
            FakeServer.respond(on: host, status: 404, json: Data(#"{"error":"not_found"}"#.utf8))
            #expect(await client.isUsernameTaken("abc") == false)
        }
    }

    @Test func resendsOnV4Only() async throws {
        let both = clients("su-resend")
        FakeServer.respond(on: both[1].host, json: Data(#"{"success":true}"#.utf8))
        await #expect(throws: LemmyError.unsupported) { try await both[0].0.resendVerificationEmail(to: "a@b.test") }
        try await both[1].0.resendVerificationEmail(to: "a@b.test")
        #expect(FakeServer.requests(on: both[1].host).first?.url.path() == "/api/v4/account/auth/resend_verification_email")
    }

    @Test(arguments: [
        ("abc", true), ("a_1", true), ("Quiet_Harbor", true), ("ab", false), ("a b", false), ("a-b", false),
        ("çınar", false), ("имя_1", true), ("имяabc", false), ("سلام", true), ("", false),
        (String(repeating: "a", count: 20), true), (String(repeating: "a", count: 21), false),
    ])
    func checksNames(_ name: String, _ valid: Bool) {
        #expect(UsernameRules.isValid(name, length: 3...20) == valid)
    }

    @Test func generatedNamesAreValid() {
        #expect(UsernameGenerator.adjectives.count > 90)
        #expect(UsernameGenerator.nouns.count > 100)
        for max in [3, 8, 12, 16, 20, 50] {
            for _ in 0..<200 {
                #expect(UsernameRules.isValid(UsernameGenerator.words(maxLength: max), length: 3...max))
                #expect(UsernameRules.isValid(UsernameGenerator.letters(maxLength: max), length: 3...max))
            }
        }
        #expect(Set((0..<100).map { _ in UsernameGenerator.words(maxLength: 20) }).count > 95)
    }

    @Test func readsInviteMode() {
        #expect(RegistrationMode(raw: "require_invitation") == .requireInvitation)
        #expect(RegistrationMode(raw: "RequireApplication") == .requireApplication)
    }
}
