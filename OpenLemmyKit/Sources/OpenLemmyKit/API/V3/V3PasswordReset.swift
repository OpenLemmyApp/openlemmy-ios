import Foundation

extension LemmyV3Client {
    public func requestPasswordReset(email: String) async throws {
        let _: IgnoredResponse = try await http.send(
            .post, "user/password_reset", body: PasswordResetBody(email: email))
    }

    public func resetPassword(code: String, to new: String) async throws {
        let _: IgnoredResponse = try await http.send(
            .post, "user/password_change", body: PasswordAfterResetBody(token: code, password: new, password_verify: new))
    }
}
