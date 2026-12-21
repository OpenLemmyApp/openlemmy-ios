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
    struct PrivateMessageReportView: Decodable {
        struct Report: Decodable {
            let id: Int
            let original_pm_text: String?
            let reason: String
            let resolved: Bool
            let published_at: Date
        }
        let private_message_report: Report
        let private_message: PrivateMessage
        let private_message_creator: Person
        let creator: Person
        let resolver: Person?
        /// About the message's sender, not the reporter.
        let creator_banned: Bool?

        var model: AdminReport {
            // The reporter is the one who received it.
            let message = OpenLemmyKit.PrivateMessage(
                id: private_message.id, content: private_message.content, creator: private_message_creator.model,
                recipient: creator.model, published: private_message.published_at, updated: private_message.updated_at,
                isDeleted: private_message.deleted ?? false, apID: private_message.ap_id.nonEmptyURL)
            return AdminReport(
                reportID: private_message_report.id, subject: .message(message), reason: private_message_report.reason,
                published: private_message_report.published_at, reporter: creator.model,
                isResolved: private_message_report.resolved, resolver: resolver?.model,
                originalText: private_message_report.original_pm_text ?? "", isSenderBanned: creator_banned ?? false)
        }
    }
    struct CommunityReportView: Decodable {
        struct Report: Decodable {
            let id: Int
            let original_community_name: String?
            let original_community_title: String?
            let original_community_summary: String?
            let reason: String
            let resolved: Bool
            let published_at: Date
        }
        let community_report: Report
        let community: Community
        let creator: Person
        let resolver: Person?

        var model: AdminReport {
            let report = community_report
            let original = [report.original_community_title, report.original_community_name, report.original_community_summary]
                .compactMap { $0.nilIfBlank }.joined(separator: "\n\n")
            return AdminReport(
                reportID: report.id, subject: .community(community.model), reason: report.reason,
                published: report.published_at, reporter: creator.model, isResolved: report.resolved,
                resolver: resolver?.model, originalText: original)
        }
    }
    /// The report list has every kind; admins handle these two here.
    struct AnyAdminReportView: Decodable {
        enum Keys: String, CodingKey { case type_ }
        let model: AdminReport?

        init(from decoder: any Decoder) throws {
            switch try decoder.container(keyedBy: Keys.self).decode(String.self, forKey: .type_) {
            case "private_message": model = try PrivateMessageReportView(from: decoder).model
            case "community": model = try CommunityReportView(from: decoder).model
            default: model = nil
            }
        }
    }
    struct RemoveCommunityBody: Encodable { let community_id: Int; let removed: Bool; let reason: String }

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

extension LemmyV4Client {
    public func adminReports(about kind: AdminReport.Kind, unresolvedOnly: Bool, cursor: String?) async throws -> Page<AdminReport> {
        try requireSignIn()
        var items: [URLQueryItem] = []
        items.add("type_", kind == .messages ? "private_messages" : "communities")
        items.add("unresolved_only", unresolvedOnly)
        // Otherwise reports from the last three days that admins share with moderators are left out.
        items.add("show_community_rule_violations", true)
        items.add("page_cursor", cursor)
        items.add("limit", PageNumber.size)
        let response: V4.Paged<V4.AnyAdminReportView> = try await http.get("report/list", query: items)
        return Page(items: response.items.compactMap(\.model), nextCursor: response.items.isEmpty ? nil : response.next_page)
    }

    public func resolve(_ report: AdminReport, _ resolved: Bool) async throws {
        try requireSignIn()
        let path = switch report.subject {
        case .message: "private_message/report/resolve"
        case .community: "community/report/resolve"
        }
        let _: IgnoredResponse = try await http.send(
            .put, path, body: V4.ResolveReportBody(report_id: report.reportID, resolved: resolved))
    }

    public func remove(communityID: Int, _ removed: Bool, reason: String) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(
            .post, "community/remove",
            body: V4.RemoveCommunityBody(
                community_id: communityID, removed: removed, reason: reason.trimmingCharacters(in: .whitespacesAndNewlines)))
    }
}
