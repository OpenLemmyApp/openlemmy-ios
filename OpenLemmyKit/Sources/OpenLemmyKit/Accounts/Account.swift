import Foundation

/// A saved way into an instance: a signed-in user, or a guest who only reads.
///
/// The login token is never stored here; it lives in the Keychain under `id`.
public struct Account: Codable, Identifiable, Hashable, Sendable {
    public var host: String
    public var username: String?
    public var personID: Int?
    public var displayName: String?
    public var avatarURL: URL?
    public var apiVersion: APIVersion
    public var addedAt: Date

    public init(
        host: String, username: String? = nil, personID: Int? = nil, displayName: String? = nil,
        avatarURL: URL? = nil, apiVersion: APIVersion, addedAt: Date = .now
    ) {
        self.host = host
        self.username = username
        self.personID = personID
        self.displayName = displayName
        self.avatarURL = avatarURL
        self.apiVersion = apiVersion
        self.addedAt = addedAt
    }

    /// `name@host` for users, `guest@host` for guests.
    public var id: String { "\(username?.lowercased() ?? "guest")@\(host)" }
    public var isGuest: Bool { username == nil }
    public var title: String { username.map { "\($0)@\(host)" } ?? host }
}

/// Where login tokens are kept.
public protocol TokenStore: Sendable {
    func token(for accountID: String) -> String?
    func setToken(_ token: String?, for accountID: String) throws
    /// Every account that has a token stored, so tokens left behind can be found.
    func storedAccountIDs() -> [String]
}

/// The list of accounts and which one is active, kept in `UserDefaults`.
public struct AccountList: Codable, Hashable, Sendable {
    public var accounts: [Account]
    public var activeID: String?

    public init(accounts: [Account] = [], activeID: String? = nil) {
        self.accounts = accounts
        self.activeID = activeID
    }

    public var active: Account? {
        accounts.first { $0.id == activeID } ?? accounts.first
    }

    /// Adds or replaces an account (same user on the same host) and makes it active.
    public mutating func upsert(_ account: Account) {
        if let index = accounts.firstIndex(where: { $0.id == account.id }) {
            var updated = account
            updated.addedAt = accounts[index].addedAt
            accounts[index] = updated
        } else {
            accounts.append(account)
        }
        activeID = account.id
    }

    public mutating func remove(id: String) {
        accounts.removeAll { $0.id == id }
        if activeID == id { activeID = accounts.first?.id }
    }

    private static let key = "accounts.v1"

    public static func load(from defaults: UserDefaults) -> AccountList {
        guard let data = defaults.data(forKey: key),
              var list = try? JSONDecoder().decode(AccountList.self, from: data) else {
            return AccountList()
        }
        // Clients build URLs from `host`, so only keep hosts that are already clean.
        list.accounts.removeAll { account in
            (try? LemmyConnector.normalizeHost(account.host)) != account.host
        }
        if let activeID = list.activeID, !list.accounts.contains(where: { $0.id == activeID }) {
            list.activeID = list.accounts.first?.id
        }
        return list
    }

    public func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
