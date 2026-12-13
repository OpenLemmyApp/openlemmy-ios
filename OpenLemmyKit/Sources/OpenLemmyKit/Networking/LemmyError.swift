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

    /// The raw Lemmy error code, when there is one.
    public var code: String? {
        if case let .server(code, _, _) = self { return code }
        return nil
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
        case let .server(code, message, _):
            return Self.describe(code: code) ?? message ?? code.replacingOccurrences(of: "_", with: " ")
        case let .http(status):
            return String(localized: "The server answered with HTTP \(status).")
        case .decoding:
            return String(localized: "The server sent a response this app does not understand yet.")
        case let .transport(message):
            return message
        case .notLoggedIn:
            return String(localized: "You need to sign in for this.")
        }
    }

    private static func describe(code: String) -> String? {
        switch code {
        case "incorrect_login", "couldnt_find_that_username_or_email":
            String(localized: "Wrong username or password.")
        case "missing_totp_token":
            String(localized: "Enter your two-factor code.")
        case "incorrect_totp_token":
            String(localized: "That two-factor code is not right.")
        case "email_not_verified":
            String(localized: "Verify your email address first.")
        case "registration_application_is_pending", "registration_application_pending":
            String(localized: "Your sign-up application is still waiting for approval.")
        case "site_ban", "person_is_banned_from_site", "site_banned":
            String(localized: "This account is banned on this instance.")
        case "rate_limit_error":
            String(localized: "Too many requests. Wait a moment and try again.")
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
