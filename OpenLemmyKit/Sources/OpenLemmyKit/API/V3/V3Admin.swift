import Foundation

// Running an instance on Lemmy 0.19.

extension V3 {
    struct ApplicationCountResponse: Decodable { let registration_applications: Int }

    struct RegistrationApplicationView: Decodable {
        struct Application: Decodable {
            let id: Int
            let answer: String
            let admin_id: Int?
            let deny_reason: String?
            let published: Date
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
                published: application.published,
                state: RegistrationApplication.state(
                    adminID: application.admin_id, accepted: creator_local_user.accepted_application ?? false,
                    denyReason: application.deny_reason),
                decidedBy: admin?.model)
        }
    }
    struct RegistrationApplicationsResponse: Decodable { let registration_applications: [RegistrationApplicationView] }
    struct RegistrationApplicationResponse: Decodable { let registration_application: RegistrationApplicationView }
    struct DecideApplicationBody: Encodable { let id: Int; let approve: Bool; let deny_reason: String? }

    struct BanPersonBody: Encodable {
        let person_id: Int
        let ban: Bool
        let remove_data: Bool?
        let reason: String?
        /// Seconds since 1970.
        let expires: Int?
    }
    struct PrivateMessageReportView: Decodable {
        struct Report: Decodable {
            let id: Int
            let original_pm_text: String?
            let reason: String
            let resolved: Bool
            let published: Date
        }
        let private_message_report: Report
        let private_message: PrivateMessage
        let private_message_creator: Person
        let creator: Person
        let resolver: Person?

        var model: AdminReport {
            let message = OpenLemmyKit.PrivateMessage(
                id: private_message.id, content: private_message.content, creator: private_message_creator.model,
                recipient: creator.model, published: private_message.published, updated: private_message.updated,
                isDeleted: private_message.deleted ?? false, apID: private_message.ap_id.nonEmptyURL)
            return AdminReport(
                reportID: private_message_report.id, subject: .message(message), reason: private_message_report.reason,
                published: private_message_report.published, reporter: creator.model,
                isResolved: private_message_report.resolved, resolver: resolver?.model,
                originalText: private_message_report.original_pm_text ?? "",
                isSenderBanned: private_message_creator.banned ?? false)
        }
    }
    struct PrivateMessageReportsResponse: Decodable { let private_message_reports: [PrivateMessageReportView] }
    struct RemoveCommunityBody: Encodable { let community_id: Int; let removed: Bool; let reason: String? }

    struct BannedPeopleResponse: Decodable {
        struct PersonView: Decodable {
            struct BannedPerson: Decodable { let ban_expires: Date? }
            let person: Person
            let ban: BannedPerson

            enum Keys: String, CodingKey { case person }
            init(from decoder: any Decoder) throws {
                person = try decoder.container(keyedBy: Keys.self).decode(Person.self, forKey: .person)
                // The same object, read again for the one field `Person` leaves out.
                ban = try decoder.container(keyedBy: Keys.self).decode(BannedPerson.self, forKey: .person)
            }
        }
        let banned: [PersonView]
    }
}

extension LemmyV3Client {
    public func registrationApplications(waitingOnly: Bool, cursor: String?) async throws -> Page<RegistrationApplication> {
        try requireSignIn()
        let page = PageNumber.current(cursor)
        var items: [URLQueryItem] = []
        items.add("unread_only", waitingOnly)
        items.add("page", page)
        items.add("limit", PageNumber.size)
        let response: V3.RegistrationApplicationsResponse = try await http.get(
            "admin/registration_application/list", query: items)
        let list = response.registration_applications
        return Page(items: list.map(\.model), nextCursor: PageNumber.next(after: page, received: list.count))
    }

    public func decide(applicationID: Int, approve: Bool, denyReason: String?) async throws -> RegistrationApplication {
        try requireSignIn()
        let body = V3.DecideApplicationBody(
            id: applicationID, approve: approve, deny_reason: approve ? nil : denyReason?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank)
        let response: V3.RegistrationApplicationResponse = try await http.send(
            .put, "admin/registration_application/approve", body: body)
        return response.registration_application.model
    }
}

extension LemmyV3Client {
    public func setInstanceBan(_ ban: InstanceBan) async throws {
        try requireSignIn()
        // Lemmy 0.19 removes the content whenever `remove_data` is true, also when a ban is
        // lifted, so it must never go out with an unban.
        let body = V3.BanPersonBody(
            person_id: ban.personID, ban: ban.isBanned, remove_data: ban.isBanned ? ban.includesContent : nil,
            reason: ban.reason.nilIfBlank, expires: ban.isBanned ? ban.expires.map { Int($0.timeIntervalSince1970) } : nil)
        let _: IgnoredResponse = try await http.send(.post, "user/ban", body: body)
    }

    /// Lemmy 0.19 sends the whole list at once.
    public func bannedPeople(cursor: String?) async throws -> Page<BannedPerson> {
        try requireSignIn()
        guard cursor == nil else { return Page(items: [], nextCursor: nil) }
        let response: V3.BannedPeopleResponse = try await http.get("user/banned")
        return Page(items: response.banned.map { BannedPerson(person: $0.person.model, expires: $0.ban.ban_expires) }, nextCursor: nil)
    }

    public func purge(_ target: PurgeTarget, reason: String) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(.post, target.path, body: target.body(reason: reason.nilIfBlank))
    }
}

extension LemmyV3Client {
    /// Lemmy 0.19 has no community reports.
    public func adminReports(about kind: AdminReport.Kind, unresolvedOnly: Bool, cursor: String?) async throws -> Page<AdminReport> {
        try requireSignIn()
        guard kind == .messages else { throw LemmyError.unsupported }
        let page = PageNumber.current(cursor)
        var items: [URLQueryItem] = []
        items.add("unresolved_only", unresolvedOnly)
        items.add("page", page)
        items.add("limit", PageNumber.size)
        let response: V3.PrivateMessageReportsResponse = try await http.get("private_message/report/list", query: items)
        let list = response.private_message_reports
        return Page(items: list.map(\.model), nextCursor: PageNumber.next(after: page, received: list.count))
    }

    public func resolve(_ report: AdminReport, _ resolved: Bool) async throws {
        try requireSignIn()
        guard case .message = report.subject else { throw LemmyError.unsupported }
        let _: IgnoredResponse = try await http.send(
            .put, "private_message/report/resolve", body: V3.ResolveReportBody(report_id: report.reportID, resolved: resolved))
    }

    public func remove(communityID: Int, _ removed: Bool, reason: String) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(
            .post, "community/remove", body: V3.RemoveCommunityBody(community_id: communityID, removed: removed, reason: reason.nilIfBlank))
    }
}
