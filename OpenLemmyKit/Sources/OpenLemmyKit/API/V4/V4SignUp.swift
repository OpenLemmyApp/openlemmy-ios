import Foundation

extension V4 {
    struct GetCaptchaResponse: Decodable {
        struct Item: Decodable { let png: String; let wav: String?; let uuid: String }
        let ok: Item?
    }
    struct RegisterBody: Encodable {
        let username: String
        let password: String
        let password_verify: String
        let email: String?
        let answer: String?
        let captcha_uuid: String?
        let captcha_answer: String?
        /// Sent only when on: off is the default everywhere.
        let show_nsfw: Bool?
        let token: String?
        let stay_logged_in: Bool
    }
    struct UsernameLookup: Decodable {
        struct View: Decodable { let person: Person }
        let person_view: View
    }
    struct ResendVerificationBody: Encodable { let email: String }
}

extension LemmyV4Client {
    public func captcha() async throws -> Captcha? {
        let response: V4.GetCaptchaResponse = try await http.get("account/auth/get_captcha")
        guard let item = response.ok else { return nil }
        guard let captcha = Captcha(id: item.uuid, png: item.png, wav: item.wav) else {
            throw LemmyError.decoding("captcha")
        }
        return captcha
    }

    public func signUp(_ form: SignUpForm) async throws -> LoginResult {
        let body = V4.RegisterBody(
            username: form.username, password: form.password, password_verify: form.password,
            email: form.email.nilIfBlank, answer: form.answer.nilIfBlank,
            captcha_uuid: form.captchaID, captcha_answer: form.captchaAnswer,
            // Said outright: an instance with a content warning would otherwise start with it on.
            show_nsfw: false,
            token: form.inviteCode.nilIfBlank, stay_logged_in: true)
        let response: V4.LoginResponse = try await http.send(.post, "account/auth/register", body: body)
        return LoginResult(
            token: response.jwt,
            registrationCreated: response.registration_created ?? false,
            verifyEmailSent: response.verify_email_sent ?? false
        )
    }

    public func isUsernameTaken(_ username: String) async -> Bool {
        let found: V4.UsernameLookup? = try? await http.get(
            "person", query: [URLQueryItem(name: "username", value: username)])
        return found != nil
    }

    public func resendVerificationEmail(to email: String) async throws {
        let _: IgnoredResponse = try await http.send(
            .post, "account/auth/resend_verification_email", body: V4.ResendVerificationBody(email: email))
    }
}
