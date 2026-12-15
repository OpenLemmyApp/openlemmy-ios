import Foundation

extension V4 {
    struct ChangePasswordBody: Encodable {
        let old_password: String
        let new_password: String
        let new_password_verify: String
        /// Without this the new login ends after a week.
        let stay_logged_in: Bool
    }
}

extension LemmyV4Client {
    public func changePassword(from old: String, to new: String) async throws -> String? {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let body = V4.ChangePasswordBody(
            old_password: old, new_password: new, new_password_verify: new, stay_logged_in: true)
        let response: V4.LoginResponse = try await http.send(.put, "account/auth/change_password", body: body)
        return response.jwt
    }
}
