import Foundation

extension V4 {
    struct PublicOAuthProvider: Decodable {
        let id: Int
        let display_name: String
        let authorization_endpoint: String
        let client_id: String
        let scopes: String
        let use_pkce: Bool?

        var model: OAuthProvider? {
            guard let url = URL(string: authorization_endpoint), url.host() != nil,
                  url.scheme?.lowercased() == "https",
                  !client_id.isEmpty else { return nil }
            return OAuthProvider(
                id: id, name: display_name, authorizationEndpoint: url, clientID: client_id,
                scopes: scopes, usesPKCE: use_pkce ?? false)
        }
    }

    struct OAuthBody: Encodable {
        let code: String
        let oauth_provider_id: Int
        let redirect_uri: String
        let username: String?
        /// Said outright for a new account, as in `RegisterBody`.
        let show_nsfw = false
        let answer: String?
        let pkce_code_verifier: String?
        let totp_2fa_token: String?
        let stay_logged_in: Bool
    }
}

extension LemmyV4Client {
    public func startOAuth(with provider: OAuthProvider) throws -> OAuthAttempt {
        guard let redirect = URL(string: "https://\(host)/oauth/callback") else { throw LemmyError.invalidInstance(host) }
        return OAuthAttempt(provider: provider, redirectURI: redirect)
    }

    public func signIn(with oauth: OAuthSignIn) async throws -> LoginResult {
        let body = V4.OAuthBody(
            code: oauth.code, oauth_provider_id: oauth.attempt.provider.id,
            redirect_uri: oauth.attempt.redirectURI.absoluteString,
            username: oauth.username.nilIfBlank, answer: oauth.answer.nilIfBlank,
            pkce_code_verifier: oauth.attempt.codeVerifier, totp_2fa_token: oauth.totp.nilIfBlank,
            stay_logged_in: true)
        let response: V4.LoginResponse = try await http.send(.post, "oauth/authenticate", body: body)
        return LoginResult(
            token: response.jwt,
            registrationCreated: response.registration_created ?? false,
            verifyEmailSent: response.verify_email_sent ?? false)
    }
}
