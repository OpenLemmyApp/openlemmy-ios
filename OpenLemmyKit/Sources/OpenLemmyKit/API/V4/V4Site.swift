import Foundation

extension V4 {
    /// The parts of `GET site` the settings screen needs; only admins get `local_site` in full.
    struct SiteSettingsResponse: Decodable {
        struct SiteView: Decodable {
            struct Site: Decodable {
                let name: String
                let summary: String?
                let sidebar: String?
                let icon: String?
                let banner: String?
                let content_warning: String?
            }
            struct LocalSite: Decodable {
                let registration_mode: String?
                let nsfw_content_disallowed: Bool?
                let email_verification_required: Bool?
                let application_question: String?
                let legal_information: String?
                let application_email_admins: Bool?
                let reports_email_admins: Bool?
                let community_creation_admin_only: Bool?
                let private_instance: Bool?
            }
            let site: Site
            let local_site: LocalSite?
        }
        let site_view: SiteView

        var model: SiteSettings {
            let site = site_view.site, local = site_view.local_site
            return SiteSettings(
                name: site.name, summary: site.summary ?? "", sidebar: site.sidebar ?? "",
                legalInformation: local?.legal_information ?? "", iconURL: site.icon.nonEmptyURL,
                bannerURL: site.banner.nonEmptyURL, registrationMode: RegistrationMode(raw: local?.registration_mode),
                applicationQuestion: local?.application_question ?? "",
                emailVerificationRequired: local?.email_verification_required ?? false,
                emailsAdminsAboutApplications: local?.application_email_admins ?? false,
                emailsAdminsAboutReports: local?.reports_email_admins ?? false,
                communityCreationAdminOnly: local?.community_creation_admin_only ?? false,
                isPrivate: local?.private_instance ?? false, allowsNSFW: !(local?.nsfw_content_disallowed ?? false),
                contentWarning: site.content_warning ?? "")
        }
    }
    struct TaglineResponse: Decodable { let tagline: SiteWire.Tagline }
    struct CreateTaglineBody: Encodable { let content: String }
    struct EditTaglineBody: Encodable { let id: Int; let content: String }
}

extension LemmyV4Client {
    public func siteSettings() async throws -> SiteSettings {
        try requireSignIn()
        let response: V4.SiteSettingsResponse = try await http.get("site")
        return response.model
    }

    public func save(_ settings: SiteSettings, from old: SiteSettings) async throws {
        try requireSignIn()
        let body = settings.changes(from: old, version: .v4)
        guard !body.isEmpty else { return }
        let _: IgnoredResponse = try await http.send(.put, "site", body: body)
    }

    public func setSiteImage(_ kind: SiteImageKind, data: Data, filename: String, mimeType: String) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.upload(
            to: http.apiBase.appending(path: Self.sitePath(kind)), field: "images[]",
            filename: filename, mimeType: mimeType, data: data)
    }

    public func removeSiteImage(_ kind: SiteImageKind) async throws {
        try requireSignIn()
        try await http.callWithoutBody(.delete, url: http.apiBase.appending(path: Self.sitePath(kind)))
    }

    private static func sitePath(_ kind: SiteImageKind) -> String {
        kind == .icon ? "site/icon" : "site/banner"
    }

    /// All of them; an instance has a handful at most, so pages are followed to the end.
    public func taglines() async throws -> [Tagline] {
        try requireSignIn()
        var all: [Tagline] = []
        var cursor: String?
        for _ in 0..<20 {
            var items: [URLQueryItem] = []
            items.add("page_cursor", cursor)
            items.add("limit", 50)
            let page: V4.Paged<SiteWire.Tagline> = try await http.get("admin/tagline/list", query: items)
            all += page.items.map(\.model)
            guard !page.items.isEmpty, let next = page.next_page else { break }
            cursor = next
        }
        return all
    }

    public func addTagline(_ content: String) async throws {
        try requireSignIn()
        let _: V4.TaglineResponse = try await http.send(
            .post, "admin/tagline", body: V4.CreateTaglineBody(content: content.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    public func editTagline(id: Int, content: String) async throws {
        try requireSignIn()
        let _: V4.TaglineResponse = try await http.send(
            .put, "admin/tagline",
            body: V4.EditTaglineBody(id: id, content: content.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    public func deleteTagline(id: Int) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(.delete, "admin/tagline", body: SiteWire.IDBody(id: id))
    }

    public func createEmoji(_ draft: CustomEmojiDraft) async throws -> CustomEmoji {
        try requireSignIn()
        let response: SiteWire.CustomEmojiResponse = try await http.send(.post, "custom_emoji", body: SiteWire.CreateEmojiBody(draft))
        guard let emoji = response.custom_emoji.model else { throw LemmyError.decoding("custom_emoji") }
        return emoji
    }

    public func editEmoji(id: Int, _ draft: CustomEmojiDraft) async throws -> CustomEmoji {
        try requireSignIn()
        let response: SiteWire.CustomEmojiResponse = try await http.send(
            .put, "custom_emoji", body: SiteWire.EditEmojiBody(id: id, draft, withShortcode: true))
        guard let emoji = response.custom_emoji.model else { throw LemmyError.decoding("custom_emoji") }
        return emoji
    }

    public func deleteEmoji(id: Int) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(.delete, "custom_emoji", body: SiteWire.IDBody(id: id))
    }
}
