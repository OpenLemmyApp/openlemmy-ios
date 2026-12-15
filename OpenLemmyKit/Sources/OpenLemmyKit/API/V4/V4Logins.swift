import Foundation

extension V4 {
    struct LoginToken: Decodable {
        let published_at: Date
        let ip: String?
        let user_agent: String?
    }
    struct ListLoginsResponse: Decodable { let logins: [LoginToken] }
}

extension LemmyV4Client {
    public func logins() async throws -> [LoginSession] {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let response: V4.ListLoginsResponse = try await http.get("account/login/list")
        return LoginSession.list(
            response.logins.map { .init(date: $0.published_at, ip: $0.ip, userAgent: $0.user_agent) },
            token: http.token)
    }
}
