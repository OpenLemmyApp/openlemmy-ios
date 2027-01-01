import Foundation

extension V3 {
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
    }
    struct UsernameLookup: Decodable {
        struct View: Decodable { let person: Person }
        let person_view: View
    }
}

extension LemmyV3Client {
    public func captcha() async throws -> Captcha? {
        let response: V3.GetCaptchaResponse = try await http.get("user/get_captcha")
        guard let item = response.ok else { return nil }
        guard let captcha = Captcha(id: item.uuid, png: item.png, wav: item.wav) else {
            throw LemmyError.decoding("captcha")
        }
        return captcha
    }

    public func signUp(_ form: SignUpForm) async throws -> LoginResult {
        let body = V3.RegisterBody(
            username: form.username, password: form.password, password_verify: form.password,
            email: form.email.nilIfBlank, answer: form.answer.nilIfBlank,
            captcha_uuid: form.captchaID, captcha_answer: form.captchaAnswer,
            // Said outright: an instance with a content warning would otherwise start with it on.
            show_nsfw: false)
        let response: V3.LoginResponse = try await http.send(.post, "user/register", body: body)
        return LoginResult(
            token: response.jwt,
            registrationCreated: response.registration_created ?? false,
            verifyEmailSent: response.verify_email_sent ?? false
        )
    }

    public func isUsernameTaken(_ username: String) async -> Bool {
        let found: V3.UsernameLookup? = try? await http.get(
            "user", query: [URLQueryItem(name: "username", value: username)])
        return found != nil
    }

    public func resendVerificationEmail(to email: String) async throws {
        throw LemmyError.unsupported
    }
}
