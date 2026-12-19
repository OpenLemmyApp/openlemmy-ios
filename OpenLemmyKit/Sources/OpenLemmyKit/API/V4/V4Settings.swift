import Foundation

// Account settings for Lemmy API v4 (1.0). The user's come from `GET account`, the
// language list from `GET site`.

extension V4 {
    struct LanguageView: Decodable {
        let id: Int
        let code: String
        let name: String

        var model: Language { Language(id: id, code: code, name: name) }
    }

    static func showsNumbers(score: Bool?, upvotes: Bool?) -> Bool? {
        score == nil && upvotes == nil ? nil : score ?? false || upvotes ?? false
    }

    struct SettingsAccountResponse: Decodable {
        struct LocalUserView: Decodable {
            struct LocalUser: Decodable {
                let email: String?
                let show_nsfw: Bool?
                let blur_nsfw: Bool?
                let show_bot_accounts: Bool?
                let default_post_sort_type: String?
                let default_comment_sort_type: String?
                let default_listing_type: String?
                let default_post_time_range_seconds: Int?
                let email_verified: Bool?
                let send_notifications_to_email: Bool?
                let totp_2fa_enabled: Bool?
                let private_messages_enabled: Bool?
                let hide_posts_with_media: Bool?
                let show_avatars: Bool?
                let collapse_bot_comments: Bool?
                let animated_images_enabled: Bool?
                let show_score: Bool?
                let show_upvotes: Bool?
            }
            struct Person: Decodable {
                let bot_account: Bool?
            }
            let local_user: LocalUser
            let person: Person
        }
        let local_user_view: LocalUserView
        let discussion_languages: [Int]?
        let keyword_blocks: [String]?

        var model: AccountSettings {
            let user = local_user_view.local_user
            return AccountSettings(
                showNSFW: user.show_nsfw ?? false,
                blurNSFW: user.blur_nsfw ?? true,
                showBotAccounts: user.show_bot_accounts ?? true,
                isBotAccount: local_user_view.person.bot_account ?? false,
                defaultListing: ListingType(lemmy: user.default_listing_type),
                defaultSort: PostSort(v4: user.default_post_sort_type, timeRange: user.default_post_time_range_seconds),
                email: user.email ?? "",
                emailVerified: user.email_verified ?? false,
                sendNotificationsToEmail: user.send_notifications_to_email ?? false,
                discussionLanguages: discussion_languages ?? [],
                twoFactorEnabled: user.totp_2fa_enabled ?? false,
                defaultCommentSort: CommentSort(lemmy: user.default_comment_sort_type),
                privateMessagesEnabled: user.private_messages_enabled ?? true,
                hidePostsWithMedia: user.hide_posts_with_media ?? false,
                display: DisplayPreferences(
                    showScores: V4.showsNumbers(score: user.show_score, upvotes: user.show_upvotes),
                    showAvatars: user.show_avatars ?? true,
                    collapseBotComments: user.collapse_bot_comments ?? false,
                    animatedImages: user.animated_images_enabled),
                blockedKeywords: keyword_blocks ?? []
            )
        }
    }

    struct SettingsSiteResponse: Decodable {
        let all_languages: [LanguageView]?
        let discussion_languages: [Int]?
    }

    struct SaveAccountSettingsBody: Encodable {
        var show_nsfw: Bool?
        var blur_nsfw: Bool?
        var show_bot_accounts: Bool?
        var bot_account: Bool?
        var default_listing_type: String?
        var default_post_sort_type: String?
        /// 0 clears the time range.
        var default_post_time_range_seconds: Int?
        var default_comment_sort_type: String?
        var email: String?
        var send_notifications_to_email: Bool?
        var discussion_languages: [Int]?
        var private_messages_enabled: Bool?
        var hide_posts_with_media: Bool?
        var show_avatars: Bool?
        var collapse_bot_comments: Bool?
        var animated_images_enabled: Bool?
        var show_score: Bool?
        var show_upvotes: Bool?
        var show_downvotes: String?
        var show_upvote_percentage: Bool?
        var blocking_keywords: [String]?

        init(_ changes: AccountSettingsChanges) {
            show_nsfw = changes.showNSFW
            blur_nsfw = changes.blurNSFW
            show_bot_accounts = changes.showBotAccounts
            bot_account = changes.isBotAccount
            default_listing_type = changes.defaultListing?.v4
            if let sort = changes.defaultSort {
                default_post_sort_type = sort.v4.sort
                default_post_time_range_seconds = sort.v4.timeRange ?? 0
            }
            default_comment_sort_type = changes.defaultCommentSort?.v4
            email = changes.email
            send_notifications_to_email = changes.sendNotificationsToEmail
            discussion_languages = changes.discussionLanguages
            private_messages_enabled = changes.privateMessagesEnabled
            hide_posts_with_media = changes.hidePostsWithMedia
            show_avatars = changes.showAvatars
            collapse_bot_comments = changes.collapseBotComments
            animated_images_enabled = changes.animatedImages
            if let show = changes.showScores {
                show_upvotes = show
                show_downvotes = show ? "show" : "hide"
                if !show {
                    show_score = false
                    show_upvote_percentage = false
                }
            }
            blocking_keywords = changes.blockedKeywords
        }
    }
}

extension LemmyV4Client {
    public func accountSettings() async throws -> AccountSettingsInfo {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        async let account: V4.SettingsAccountResponse = http.get("account")
        async let site: V4.SettingsSiteResponse = http.get("site")
        let (mine, instance) = try await (account, site)
        return AccountSettingsInfo(
            settings: mine.model,
            languages: Language.allowed(
                all: (instance.all_languages ?? []).map(\.model),
                allowedIDs: instance.discussion_languages ?? [])
        )
    }

    public func saveAccountSettings(_ new: AccountSettings, from old: AccountSettings) async throws {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let changes = AccountSettingsChanges(from: old, to: new)
        guard !changes.isEmpty else { return }
        let _: IgnoredResponse = try await http.send(
            .put, "account/settings/save", body: V4.SaveAccountSettingsBody(changes))
    }
}
