import Foundation

/// A link that lets somebody sign up on an instance open to invited people only.
/// Lemmy 1.0 and later.
public struct Invite: Sendable, Hashable, Identifiable {
    public let token: String
    /// Nil for no limit. Lemmy deletes an invite once it is used up.
    public let maxUses: Int?
    public let uses: Int
    public let expires: Date?
    public let created: Date

    public var id: String { token }

    public init(token: String, maxUses: Int?, uses: Int, expires: Date?, created: Date) {
        self.token = token
        self.maxUses = maxUses
        self.uses = uses
        self.expires = expires
        self.created = created
    }

    public func isExpired(at now: Date = .now) -> Bool { expires.map { $0 < now } ?? false }

    /// The sign-up page of the instance's website, with the code filled in.
    public func link(host: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = OnionAddress.isOnion(host) ? "http" : "https"
        parts.host = host
        parts.path = "/signup"
        parts.queryItems = [URLQueryItem(name: "token", value: token)]
        return parts.url
    }
}

/// A private note about a person, which only you see.
public enum PersonNote {
    public static let maxLength = 10_000
}
