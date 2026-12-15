import Foundation

/// What an authenticator app needs to make codes for the account.
public struct TwoFactorSetup: Hashable, Sendable {
    /// An `otpauth://totp/…` link: authenticator apps open it or scan it as a QR code.
    public let url: URL
    /// The same key as text, for typing in by hand.
    public let key: String

    /// Nil unless the link really is a one-time code link. It comes from the server, and
    /// the app offers to open it, so nothing else may pass.
    public init?(link: String) {
        guard let url = URL(string: link), let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "otpauth", parts.host?.lowercased() == "totp",
              let key = parts.queryItems?.first(where: { $0.name.lowercased() == "secret" })?.value,
              !key.isEmpty
        else { return nil }
        self.url = url
        self.key = key
    }

    /// The key in groups of four, easier to read and type. Authenticator apps ignore the spaces.
    public var groupedKey: String {
        stride(from: 0, to: key.count, by: 4).map { start in
            String(key.dropFirst(start).prefix(4))
        }.joined(separator: " ")
    }
}

public enum TwoFactorCode {
    /// The six digits of what was typed or pasted ("123 456" is common), or nil if it is
    /// not a whole code.
    public static func digits(in text: String) -> String? {
        let digits = text.filter { !$0.isWhitespace && $0 != "-" }
        guard digits.count == 6, digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return digits
    }
}
