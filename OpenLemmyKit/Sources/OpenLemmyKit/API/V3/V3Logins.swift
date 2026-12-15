import Foundation

extension V3 {
    struct LoginToken: Decodable {
        let published: Date
        let ip: String?
        let user_agent: String?
    }
}

extension LemmyV3Client {
    public func logins() async throws -> [LoginSession] {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let logins: [V3.LoginToken] = try await http.get("user/list_logins")
        return LoginSession.list(
            logins.map { .init(date: $0.published, ip: $0.ip, userAgent: $0.user_agent) }, token: http.token)
    }
}
