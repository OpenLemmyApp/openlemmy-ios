import Foundation

extension V3 {
    /// The parts of `GET site` the settings screen needs; only admins get `local_site` in full.
    struct SiteSettingsResponse: Decodable {
        struct SiteView: Decodable {
            struct Site: Decodable {
                let name: String
                let description: String?
                let sidebar: String?
                let icon: String?
                let banner: String?
                let content_warning: String?
            }
            struct LocalSite: Decodable {
                let registration_mode: String?
                let enable_nsfw: Bool?
                let require_email_verification: Bool?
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
        let taglines: [SiteWire.Tagline]?

        var model: SiteSettings {
            let site = site_view.site, local = site_view.local_site
            return SiteSettings(
                name: site.name, summary: site.description ?? "", sidebar: site.sidebar ?? "",
                legalInformation: local?.legal_information ?? "", iconURL: site.icon.nonEmptyURL,
                bannerURL: site.banner.nonEmptyURL, registrationMode: RegistrationMode(raw: local?.registration_mode),
                applicationQuestion: local?.application_question ?? "",
                emailVerificationRequired: local?.require_email_verification ?? false,
                emailsAdminsAboutApplications: local?.application_email_admins ?? false,
                emailsAdminsAboutReports: local?.reports_email_admins ?? false,
                communityCreationAdminOnly: local?.community_creation_admin_only ?? false,
                isPrivate: local?.private_instance ?? false, allowsNSFW: local?.enable_nsfw ?? false,
                contentWarning: site.content_warning ?? "")
        }
    }
    struct TaglinesBody: Encodable { let taglines: [String] }
}

extension LemmyV3Client {
    public func siteSettings() async throws -> SiteSettings {
        try requireSignIn()
        let response: V3.SiteSettingsResponse = try await http.get("site")
        return response.model
    }

    public func save(_ settings: SiteSettings, from old: SiteSettings) async throws {
        try requireSignIn()
        let body = settings.changes(from: old, version: .v3)
        guard !body.isEmpty else { return }
        let _: IgnoredResponse = try await http.send(.put, "site", body: body)
    }

    public func setSiteImage(_ kind: SiteImageKind, data: Data, filename: String, mimeType: String) async throws {
        // Lemmy 0.19 has no endpoint for these: upload, then point the site at it.
        let image = try await uploadImage(data, filename: filename, mimeType: mimeType)
        do {
            try await saveSiteImageURL(kind, image.url.absoluteString)
        } catch {
            try? await deleteImage(image)
            throw error
        }
    }

    public func removeSiteImage(_ kind: SiteImageKind) async throws {
        try await saveSiteImageURL(kind, "")
    }

    private func saveSiteImageURL(_ kind: SiteImageKind, _ url: String) async throws {
        try requireSignIn()
        let key = kind == .icon ? "icon" : "banner"
        let _: IgnoredResponse = try await http.send(.put, "site", body: [key: JSONValue.string(url)])
    }

    // Lemmy 0.19 keeps taglines as one list that is replaced as a whole.

    public func taglines() async throws -> [Tagline] {
        try requireSignIn()
        let response: V3.SiteSettingsResponse = try await http.get("site")
        return response.taglines?.map(\.model) ?? []
    }

    public func addTagline(_ content: String) async throws {
        try await replaceTaglines { $0.map(\.content) + [content] }
    }

    public func editTagline(id: Int, content: String) async throws {
        try await replaceTaglines { list in list.map { $0.id == id ? content : $0.content } }
    }

    public func deleteTagline(id: Int) async throws {
        try await replaceTaglines { list in list.filter { $0.id != id }.map(\.content) }
    }

    private func replaceTaglines(_ change: ([Tagline]) -> [String]) async throws {
        let current = try await taglines()
        let texts = change(current).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let _: IgnoredResponse = try await http.send(.put, "site", body: V3.TaglinesBody(taglines: texts))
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
            .put, "custom_emoji", body: SiteWire.EditEmojiBody(id: id, draft, withShortcode: false))
        guard let emoji = response.custom_emoji.model else { throw LemmyError.decoding("custom_emoji") }
        return emoji
    }

    public func deleteEmoji(id: Int) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(.post, "custom_emoji/delete", body: SiteWire.IDBody(id: id))
    }
}
