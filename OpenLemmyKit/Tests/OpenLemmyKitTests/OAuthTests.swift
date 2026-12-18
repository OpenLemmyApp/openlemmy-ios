import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Sign in with OAuth")
struct OAuthTests {
    private let provider = OAuthProvider(
        id: 7, name: "Test ID", authorizationEndpoint: URL(string: "https://id.example/auth?prompt=login")!,
        clientID: "lemmy-app", scopes: "openid email", usesPKCE: true)
    private func client(_ host: String) -> LemmyV4Client { LemmyV4Client(host: host, token: nil, session: FakeServer.session) }

    @Test func readsProvidersFromSite() async throws {
        let host = "oauth.site.test"
        FakeServer.respond(on: host, json: Data(#"""
            {"version":"1.0.0","site_view":{"site":{"name":"T"},"local_site":{"oauth_registration":true}},
             "oauth_providers":[
               {"id":1,"display_name":"Good","authorization_endpoint":"https://id.example/auth","client_id":"c","scopes":"openid","use_pkce":true},
               {"id":2,"display_name":"Plain http","authorization_endpoint":"http://id.example/auth","client_id":"c","scopes":"openid"},
               {"id":3,"display_name":"No client","authorization_endpoint":"https://id.example/auth","client_id":"","scopes":"openid"}]}
            """#.utf8))
        let info = try await client(host).instanceInfo()
        #expect(info.oauthProviders.map(\.name) == ["Good"], "only https endpoints with a client id")
        #expect(info.oauthProviders.first?.usesPKCE == true)
        #expect(info.oauthSignUpOpen)
    }

    @Test func buildsTheSignInPage() throws {
        let attempt = try client("lemmy.example").startOAuth(with: provider)
        #expect(attempt.redirectURI.absoluteString == "https://lemmy.example/oauth/callback")
        #expect(attempt.state.count == 43)
        let verifier = try #require(attempt.codeVerifier)
        #expect(verifier.range(of: #"^[A-Za-z0-9\-._~]{43,128}$"#, options: .regularExpression) != nil)
        #expect(verifier != attempt.state)
        let items = try #require(URLComponents(url: attempt.authorizationURL, resolvingAgainstBaseURL: false)?.queryItems)
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        #expect(value("prompt") == "login", "keeps the provider's own query")
        #expect(value("response_type") == "code")
        #expect(value("client_id") == "lemmy-app")
        #expect(value("redirect_uri") == "https://lemmy.example/oauth/callback")
        #expect(value("scope") == "openid email")
        #expect(value("state") == attempt.state)
        #expect(value("code_challenge_method") == "S256")
        #expect(value("code_challenge") == OAuthAttempt.challenge(for: verifier))
        // RFC 7636 appendix B.
        #expect(OAuthAttempt.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")

        let noPKCE = OAuthProvider(id: 1, name: "x", authorizationEndpoint: provider.authorizationEndpoint, clientID: "c", scopes: "s", usesPKCE: false)
        let plain = try client("lemmy.example").startOAuth(with: noPKCE)
        #expect(plain.codeVerifier == nil)
        #expect(!plain.authorizationURL.absoluteString.contains("code_challenge"))
        #expect(try client("lemmy.example").startOAuth(with: provider).state != attempt.state)
    }

    @Test func readsTheWayBack() throws {
        let attempt = try client("lemmy.example").startOAuth(with: provider)
        func answer(_ text: String) -> OAuthAttempt.Answer { attempt.answer(for: URL(string: text)!) }
        #expect(answer("https://id.example/auth?x=1") == .notRedirect)
        #expect(answer("https://lemmy.example/oauth/other?code=1") == .notRedirect)
        #expect(answer("https://evil.example/oauth/callback?code=1&state=\(attempt.state)") == .notRedirect)
        #expect(answer("https://LEMMY.example/oauth/callback?code=abc&state=\(attempt.state)") == .code("abc"))
        #expect(answer("https://lemmy.example/oauth/callback?code=abc&state=wrong") == .failed(nil))
        #expect(answer("https://lemmy.example/oauth/callback?code=abc") == .failed(nil))
        #expect(answer("https://lemmy.example/oauth/callback?error=access_denied&error_description=No&state=\(attempt.state)") == .failed("No"))
        #expect(answer("https://lemmy.example/oauth/callback?state=\(attempt.state)") == .failed(nil))
        #expect(answer("https://lemmy.example/oauth/callback?error=x&error_description=The+user+said+no&state=\(attempt.state)") == .failed("The user said no"))
        #expect(answer("https://lemmy.example/oauth/callback?code=a%2Bb&state=\(attempt.state)") == .code("a+b"))
    }

    @Test func signsIn() async throws {
        let host = "oauth.login.test"
        FakeServer.respond(on: host, json: Data(#"{"jwt":"tok","registration_created":false,"verify_email_sent":false}"#.utf8))
        let attempt = try client(host).startOAuth(with: provider)
        let result = try await client(host).signIn(with: OAuthSignIn(attempt: attempt, code: "the-code", username: " ", answer: "hi", totp: nil))
        #expect(result.token == "tok")
        let request = try #require(FakeServer.requests(on: host).last)
        #expect(request.url.path() == "/api/v4/oauth/authenticate")
        let body = try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
        #expect(body["code"] as? String == "the-code")
        #expect(body["oauth_provider_id"] as? Int == 7)
        #expect(body["redirect_uri"] as? String == "https://\(host)/oauth/callback")
        #expect(body["pkce_code_verifier"] as? String == attempt.codeVerifier)
        #expect(body["username"] == nil, "blank is left out")
        #expect(body["answer"] as? String == "hi")
        #expect(body["stay_logged_in"] as? Bool == true)
    }

    @Test func oldLemmyHasNone() async {
        let old = LemmyV3Client(host: "old.test", token: nil, session: FakeServer.session)
        #expect(throws: LemmyError.unsupported) { try old.startOAuth(with: provider) }
    }
}
