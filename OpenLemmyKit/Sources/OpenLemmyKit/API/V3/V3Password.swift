import Foundation

extension V3 {
    struct ChangePasswordBody: Encodable {
        let old_password: String
        let new_password: String
        let new_password_verify: String
    }
}

extension LemmyV3Client {
    public func changePassword(from old: String, to new: String) async throws -> String? {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let body = V3.ChangePasswordBody(old_password: old, new_password: new, new_password_verify: new)
        let response: V3.LoginResponse = try await http.send(.put, "user/change_password", body: body)
        return response.jwt
    }
}
