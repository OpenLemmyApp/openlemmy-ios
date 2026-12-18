import Foundation

// Running an instance on Lemmy 1.0.

extension V4 {
    struct RegistrationApplicationView: Decodable {
        struct Application: Decodable {
            let id: Int
            let answer: String
            let admin_id: Int?
            let deny_reason: String?
            let published_at: Date
        }
        struct LocalUser: Decodable {
            let email: String?
            let email_verified: Bool?
            let accepted_application: Bool?
        }
        let registration_application: Application
        let creator_local_user: LocalUser
        let creator: Person
        let admin: Person?

        var model: RegistrationApplication {
            let application = registration_application
            return RegistrationApplication(
                id: application.id, person: creator.model, answer: application.answer,
                email: creator_local_user.email.nilIfBlank, isEmailVerified: creator_local_user.email_verified ?? false,
                published: application.published_at,
                state: RegistrationApplication.state(
                    adminID: application.admin_id, accepted: creator_local_user.accepted_application ?? false,
                    denyReason: application.deny_reason),
                decidedBy: admin?.model)
        }
    }
    struct RegistrationApplicationResponse: Decodable { let registration_application: RegistrationApplicationView }
    struct DecideApplicationBody: Encodable { let id: Int; let approve: Bool; let deny_reason: String? }

    struct BanPersonBody: Encodable {
        let person_id: Int
        let ban: Bool
        let remove_or_restore_data: Bool
        let reason: String
        /// Seconds since 1970.
        let expires_at: Int?
    }
    struct LocalUserView: Decodable {
        let person: Person
        let banned: Bool?
        let ban_expires_at: Date?
    }
}

extension LemmyV4Client {
    public func registrationApplications(waitingOnly: Bool, cursor: String?) async throws -> Page<RegistrationApplication> {
        try requireSignIn()
        var items: [URLQueryItem] = []
        items.add("unread_only", waitingOnly)
        items.add("page_cursor", cursor)
        items.add("limit", PageNumber.size)
        let response: V4.Paged<V4.RegistrationApplicationView> = try await http.get(
            "admin/registration_application/list", query: items)
        return Page(items: response.items.map(\.model), nextCursor: response.items.isEmpty ? nil : response.next_page)
    }

    public func decide(applicationID: Int, approve: Bool, denyReason: String?) async throws -> RegistrationApplication {
        try requireSignIn()
        let body = V4.DecideApplicationBody(
            id: applicationID, approve: approve, deny_reason: approve ? nil : denyReason?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank)
        let response: V4.RegistrationApplicationResponse = try await http.send(
            .put, "admin/registration_application/approve", body: body)
        return response.registration_application.model
    }
}

extension LemmyV4Client {
    public func setInstanceBan(_ ban: InstanceBan) async throws {
        try requireSignIn()
        let body = V4.BanPersonBody(
            person_id: ban.personID, ban: ban.isBanned, remove_or_restore_data: ban.includesContent,
            reason: ban.reason.trimmingCharacters(in: .whitespacesAndNewlines),
            expires_at: ban.isBanned ? ban.expires.map { Int($0.timeIntervalSince1970) } : nil)
        let _: IgnoredResponse = try await http.send(.post, "admin/ban", body: body)
    }

    public func bannedPeople(cursor: String?) async throws -> Page<BannedPerson> {
        try requireSignIn()
        var items: [URLQueryItem] = []
        items.add("banned_only", true)
        items.add("page_cursor", cursor)
        items.add("limit", PageNumber.size)
        let response: V4.Paged<V4.LocalUserView> = try await http.get("admin/users", query: items)
        let banned = response.items.filter { $0.banned != false }
        return Page(
            items: banned.map { BannedPerson(person: $0.person.model, expires: $0.ban_expires_at) },
            nextCursor: response.items.isEmpty ? nil : response.next_page)
    }

    /// Lemmy 1.0 wants a reason, which may be empty.
    public func purge(_ target: PurgeTarget, reason: String) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(
            .post, target.path, body: target.body(reason: reason.trimmingCharacters(in: .whitespacesAndNewlines)))
    }
}
