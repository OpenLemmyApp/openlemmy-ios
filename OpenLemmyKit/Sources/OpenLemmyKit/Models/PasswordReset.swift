import Foundation

/// The link in a password reset email: `https://host/password_change/<code>`.
public struct PasswordResetLink: Equatable, Sendable {
    public let code: String
    /// Nil when only the code was given.
    public let host: String?

    /// Takes the link, the code alone, or any text with the link in it, such as the whole email.
    public init?(_ text: String) {
        if let match = text.firstMatch(of: /(?i)https?:\/\/([^\s\/:]+)(?::\d+)?\/password_change\/([0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12})/) {
            host = match.1.lowercased()
            code = match.2.lowercased()
        } else if let match = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .wholeMatch(of: /(?i)[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}/) {
            host = nil
            code = match.0.lowercased()
        } else {
            return nil
        }
    }
}

/// The same in both API versions.
struct PasswordResetBody: Encodable { let email: String }
struct PasswordAfterResetBody: Encodable {
    let token: String
    let password: String
    let password_verify: String
}
