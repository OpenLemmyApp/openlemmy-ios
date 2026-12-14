import Foundation

// Account settings for Lemmy API v3 (0.19). They come with `GET site`, under `my_user`.

extension V3 {
    struct LanguageView: Decodable {
        let id: Int
        let code: String
        let name: String

        var model: Language { Language(id: id, code: code, name: name) }
    }

    /// Only the parts of `GET site` the settings screen needs.
    struct SettingsSiteResponse: Decodable {
        struct MyUser: Decodable {
            struct LocalUserView: Decodable {
                struct LocalUser: Decodable {
                    let email: String?
                    let show_nsfw: Bool?
                    let blur_nsfw: Bool?
                    let show_bot_accounts: Bool?
                    let default_sort_type: String?
                    let default_listing_type: String?
                    let email_verified: Bool?
                    let send_notifications_to_email: Bool?
                    let totp_2fa_enabled: Bool?
                }
                struct Person: Decodable {
                    let bot_account: Bool?
                }
                let local_user: LocalUser
                let person: Person
            }
            let local_user_view: LocalUserView
            let discussion_languages: [Int]?
        }

        let all_languages: [LanguageView]?
        /// The languages this instance allows. Empty means all of them.
        let discussion_languages: [Int]?
        let my_user: MyUser?

        func model() throws -> AccountSettingsInfo {
            guard let my_user else { throw LemmyError.notLoggedIn }
            let user = my_user.local_user_view.local_user
            let settings = AccountSettings(
                showNSFW: user.show_nsfw ?? false,
                blurNSFW: user.blur_nsfw ?? true,
                showBotAccounts: user.show_bot_accounts ?? true,
                isBotAccount: my_user.local_user_view.person.bot_account ?? false,
                defaultListing: ListingType(lemmy: user.default_listing_type),
                defaultSort: PostSort(v3: user.default_sort_type),
                email: user.email ?? "",
                emailVerified: user.email_verified ?? false,
                sendNotificationsToEmail: user.send_notifications_to_email ?? false,
                discussionLanguages: my_user.discussion_languages ?? [],
                twoFactorEnabled: user.totp_2fa_enabled ?? false
            )
            return AccountSettingsInfo(
                settings: settings,
                languages: Language.allowed(all: (all_languages ?? []).map(\.model), allowedIDs: discussion_languages ?? [])
            )
        }
    }

    struct SaveAccountSettingsBody: Encodable {
        var show_nsfw: Bool?
        var blur_nsfw: Bool?
        var show_bot_accounts: Bool?
        var bot_account: Bool?
        var default_listing_type: String?
        var default_sort_type: String?
        var email: String?
        var send_notifications_to_email: Bool?
        var discussion_languages: [Int]?

        init(_ changes: AccountSettingsChanges) {
            show_nsfw = changes.showNSFW
            blur_nsfw = changes.blurNSFW
            show_bot_accounts = changes.showBotAccounts
            bot_account = changes.isBotAccount
            default_listing_type = changes.defaultListing?.v3
            default_sort_type = changes.defaultSort?.v3
            email = changes.email
            send_notifications_to_email = changes.sendNotificationsToEmail
            discussion_languages = changes.discussionLanguages
        }
    }
}

extension Language {
    /// The instance's allowed languages, keeping the order of the full list. An empty
    /// allowed list means every language is allowed.
    static func allowed(all: [Language], allowedIDs: [Int]) -> [Language] {
        guard !allowedIDs.isEmpty else { return all }
        let allowed = Set(allowedIDs)
        return all.filter { allowed.contains($0.id) }
    }
}

extension LemmyV3Client {
    public func accountSettings() async throws -> AccountSettingsInfo {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let site: V3.SettingsSiteResponse = try await http.get("site")
        return try site.model()
    }

    public func saveAccountSettings(_ new: AccountSettings, from old: AccountSettings) async throws {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let changes = AccountSettingsChanges(from: old, to: new)
        guard !changes.isEmpty else { return }
        // 0.19 has no comment sort, message switch or media filter in its settings.
        let _: IgnoredResponse = try await http.send(
            .put, "user/save_user_settings", body: V3.SaveAccountSettingsBody(changes))
    }
}
