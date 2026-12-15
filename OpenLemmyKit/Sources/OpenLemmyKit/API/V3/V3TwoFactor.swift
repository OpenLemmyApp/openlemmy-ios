import Foundation

extension V3 {
    struct TotpSecretResponse: Decodable { let totp_secret_url: String }
    struct SetTotpBody: Encodable { let totp_token: String; let enabled: Bool }
    struct SetTotpResponse: Decodable { let enabled: Bool }
}

extension LemmyV3Client {
    public func startTwoFactorSetup() async throws -> TwoFactorSetup {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let response: V3.TotpSecretResponse = try await http.send(.post, "user/totp/generate", body: V3.EmptyBody())
        // The link holds the secret, so it stays out of the error.
        guard let setup = TwoFactorSetup(link: response.totp_secret_url) else {
            throw LemmyError.decoding("totp_secret_url")
        }
        return setup
    }

    public func setTwoFactor(_ enabled: Bool, code: String) async throws -> Bool {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let response: V3.SetTotpResponse = try await http.send(
            .post, "user/totp/update", body: V3.SetTotpBody(totp_token: code, enabled: enabled))
        return response.enabled
    }
}
