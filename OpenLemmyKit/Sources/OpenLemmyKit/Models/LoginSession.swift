import Foundation

/// One login of the account, as the instance remembers it: an app or browser that signed in
/// and has not signed out. Lemmy only lists these; it has no way to end a single one.
public struct LoginSession: Identifiable, Hashable, Sendable {
    /// Place in the list. Lemmy gives logins no ID.
    public let id: Int
    public let date: Date
    /// Where the login came from. Can be the address of a proxy or VPN.
    public let ip: String?
    /// What the app or browser called itself. Anything can be in here, so show it as plain text.
    public let userAgent: String?
    /// The login this client is using.
    public let isCurrent: Bool

    public init(id: Int, date: Date, ip: String?, userAgent: String?, isCurrent: Bool) {
        self.id = id
        self.date = date
        self.ip = ip
        self.userAgent = userAgent
        self.isCurrent = isCurrent
    }

    struct Raw {
        let date: Date
        let ip: String?
        let userAgent: String?
    }

    /// Newest first, with the login made by `token` marked.
    ///
    /// Lemmy does not say which login is the current one. It writes the time into the token
    /// right before it stores the login, so the two times are almost equal. If more than one
    /// login fits, none is marked: pointing at the wrong one would be worse.
    static func list(_ raw: [Raw], token: String?) -> [LoginSession] {
        let sorted = raw.sorted { $0.date > $1.date }
        var current: Int?
        if let issued = token.flatMap(issueDate(of:)) {
            let matches = sorted.indices.filter { abs(sorted[$0].date.timeIntervalSince(issued)) <= 5 }
            if matches.count == 1 { current = matches[0] }
        }
        return sorted.enumerated().map { index, login in
            LoginSession(
                id: index, date: login.date, ip: login.ip.nilIfBlank,
                userAgent: login.userAgent.nilIfBlank, isCurrent: index == current)
        }
    }

    /// The `iat` time inside a login token. Only read to compare; nothing trusts it.
    static func issueDate(of token: String) -> Date? {
        struct Claims: Decodable { let iat: Double }
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var payload = String(parts[1]).replacing("-", with: "+").replacing("_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload),
              let claims = try? JSONDecoder().decode(Claims.self, from: data) else { return nil }
        return Date(timeIntervalSince1970: claims.iat)
    }
}

/// A short name for what is behind a user agent.
public struct UserAgentSummary: Hashable, Sendable {
    /// "Firefox" or "OpenLemmy", or the start of the text when it is not a known browser.
    public let name: String
    /// "Windows" or "iPhone", when the text says so.
    public let system: String?

    public init?(_ userAgent: String?) {
        guard let text = userAgent.nilIfBlank else { return nil }
        system = Self.systems.first { text.contains($0.mark) }?.name
        if text.hasPrefix("Mozilla/") {
            name = Self.browsers.first { text.contains($0.mark) }?.name ?? String(localized: "Browser")
        } else {
            // Apps usually send "Name/version (details)".
            let end = text.firstIndex { $0 == "/" || $0 == "(" } ?? text.endIndex
            name = String(text[..<end]).nilIfBlank?.trimmingCharacters(in: .whitespaces) ?? text
        }
    }

    // Order matters: Edge and Opera also say Chrome, and Chrome also says Safari.
    private static let browsers: [(mark: String, name: String)] = [
        ("Edg", "Edge"), ("OPR/", "Opera"), ("SamsungBrowser/", "Samsung Internet"),
        ("Firefox/", "Firefox"), ("FxiOS/", "Firefox"), ("CriOS/", "Chrome"), ("Chrome/", "Chrome"),
        ("Version/", "Safari"),
    ]
    // Android also says Linux, and iPhones say "like Mac OS X".
    private static let systems: [(mark: String, name: String)] = [
        ("iPhone", "iPhone"), ("iPad", "iPad"), ("Android", "Android"), ("Windows", "Windows"),
        ("Macintosh", "Mac"), ("CrOS", "ChromeOS"), ("Linux", "Linux"), ("iOS", "iOS"),
    ]
}
