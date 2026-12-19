import Foundation

/// Everything that can go wrong while talking to a Lemmy instance.
public enum LemmyError: Error, Sendable, Equatable {
    /// The host the user typed cannot be turned into a URL.
    case invalidInstance(String)
    /// The server answered with an error code such as `incorrect_login`.
    case server(code: String, message: String?, status: Int)
    /// The request failed with an HTTP status and no Lemmy error body.
    case http(status: Int)
    /// The response did not match what we expected.
    case decoding(String)
    /// No connection, timeout, TLS failure and so on.
    case transport(String)
    /// The action needs a signed-in account.
    case notLoggedIn
    /// The instance runs a Lemmy version that does not offer this.
    case unsupported
    /// A protection service in front of the instance (Cloudflare and the like) wanted a
    /// browser check instead of answering. Happens most often to requests through Tor.
    case browserCheck(host: String)

    /// The raw Lemmy error code, when there is one.
    public var code: String? {
        if case let .server(code, _, _) = self { return code }
        return nil
    }

    /// True when a community with the wanted name exists.
    public var isAlreadyTaken: Bool {
        code == "already_exists" || code == "community_already_exists"
    }

    /// True when the server wants a two-factor code before it lets the user in.
    public var needsTOTP: Bool {
        code == "missing_totp_token" || code == "incorrect_totp_token"
    }
}

extension LemmyError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case let .invalidInstance(host):
            return String(localized: "“\(host)” is not a valid instance address.")
        case let .server(code: "registration_denied", message: reason?, _) where !reason.isEmpty:
            return String(localized: "The instance's admins turned down your application: \(reason)")
        case let .server(code, message, _):
            return Self.describe(code: code) ?? message ?? code.replacingOccurrences(of: "_", with: " ")
        case .http(status: 413):
            return String(localized: "That file is too large for this instance.")
        case let .http(status):
            return String(localized: "The server answered with HTTP \(status).")
        case .decoding:
            return String(localized: "The server sent a response this app does not understand yet.")
        case let .transport(message):
            return message
        case .notLoggedIn:
            return String(localized: "You need to sign in for this.")
        case .unsupported:
            return String(localized: "This instance runs a Lemmy version that does not offer this.")
        case let .browserCheck(host):
            return String(localized: "\(host) asked for a browser check instead of answering. Instances do this most often to Tor: try New identity in Settings → Tor, or use this instance without Tor.")
        }
    }

    private static func describe(code: String) -> String? {
        switch code {
        case "incorrect_login", "couldnt_find_that_username_or_email":
            String(localized: "Wrong username or password.")
        case "invalid_password":
            String(localized: "The password must be 10 to 60 characters.")
        case "passwords_do_not_match":
            String(localized: "The new passwords don't match.")
        case "missing_totp_token":
            String(localized: "Enter your two-factor code.")
        case "incorrect_totp_token":
            String(localized: "That two-factor code is not right.")
        case "totp_already_enabled":
            String(localized: "Two-factor sign-in is already on.")
        case "missing_totp_secret":
            String(localized: "The setup is no longer valid. Start it again.")
        case "oauth_authorization_invalid", "oauth_login_failed", "invalid_code_verifier":
            String(localized: "The sign-in service's answer was not accepted. Try again.")
        case "oauth_registration_closed":
            String(localized: "This instance doesn't make new accounts through that service. Sign in with an account you already have here.")
        case "oauth_id_claim_missing", "oauth_username_claim_missing":
            String(localized: "The sign-in service didn't share what the instance needs. Its admins have to fix the setup.")
        case "registration_username_required":
            String(localized: "Pick a username for your new account.")
        case "registration_closed":
            String(localized: "This instance does not take new accounts right now.")
        case "registration_application_answer_required":
            String(localized: "Answer the instance's question first.")
        case "registration_denied":
            String(localized: "The instance's admins turned down your application.")
        case "captcha_incorrect":
            String(localized: "Those were not the right characters. Try the new picture.")
        case "user_already_exists", "username_already_taken":
            String(localized: "Somebody already has this username here.")
        case "email_already_exists", "email_already_taken":
            String(localized: "There is already an account with this email address here.")
        case "email_required":
            String(localized: "This instance needs your email address.")
        case "invalid_email_address":
            String(localized: "That is not a valid email address.")
        case "invalid_name":
            String(localized: "The instance does not accept this name. Use letters, digits and _ only.")
        case "slurs":
            String(localized: "The instance blocks a word you used.")
        case "missing_invite_token", "invalid_invite_token":
            String(localized: "You need a valid invite code for this instance.")
        case "email_send_failed", "no_email_setup":
            String(localized: "The instance could not send its email. Its admins have to fix that.")
        case "email_not_verified":
            String(localized: "Verify your email address first.")
        case "registration_application_is_pending", "registration_application_pending":
            String(localized: "Your sign-up application is still waiting for approval.")
        case "site_ban", "person_is_banned_from_site", "site_banned":
            String(localized: "This account is banned on this instance.")
        case "couldnt_create_post", "couldnt_create_comment":
            String(localized: "The instance could not save this. Try again.")
        case "no_post_edit_allowed", "no_comment_edit_allowed":
            String(localized: "You can only change your own posts and comments.")
        case "locked":
            String(localized: "This post is locked. New comments are not allowed.")
        case "invalid_post_title":
            String(localized: "The title must be 3 to 200 characters, on one line.")
        case "invalid_url":
            String(localized: "That link is not a valid web address.")
        case "only_mods_can_post_in_community":
            String(localized: "Only moderators can post in this community.")
        case "banned_from_community", "person_is_banned_from_community":
            String(localized: "You are banned from this community.")
        case "cant_block_local_instance":
            String(localized: "You can't block the instance your account is on.")
        case "rate_limit_error":
            String(localized: "Too many requests. Wait a moment and try again.")
        case "block_keyword_too_short", "block_keyword_too_long":
            String(localized: "A blocked keyword must be 3 to 50 characters.")
        case "not_a_moderator", "not_a_mod_or_admin":
            String(localized: "Only moderators of this community can do this.")
        case "not_higher_mod":
            String(localized: "This person moderates here too, and has been a moderator longer than you. Only those above them can do this.")
        case "not_top_mod", "not_an_admin":
            String(localized: "Only the community's top moderator or an admin can do this.")
        case "cannot_leave_mod":
            String(localized: "You are the only moderator. Add somebody else first.")
        case "community_user_already_banned":
            String(localized: "This person is already banned here.")
        case "community_moderator_already_exists":
            String(localized: "This person already moderates the community.")
        case "only_admins_can_create_communities":
            String(localized: "On this instance only admins can make communities.")
        case "community_already_exists":
            String(localized: "There is already a community with this name here.")
        case "too_many_invites":
            String(localized: "You have as many invites as this instance allows. Delete one first; expired ones count too.")
        case "settings_backup_limit":
            String(localized: "The instance allows this only rarely, usually once a day, and saving and restoring count together. Try again tomorrow.")
        case "not_logged_in", "incorrect_login_token":
            String(localized: "Your session expired. Sign in again.")
        default:
            nil
        }
    }
}

/// The JSON body Lemmy returns on failure (`{"error": "...", "message": "..."}`).
struct LemmyErrorBody: Decodable {
    let error: String
    let message: String?
}
