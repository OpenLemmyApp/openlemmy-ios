import CommonCrypto
import CryptoKit
import Foundation

// Private messages kept on the device, and the way the person sorts their chats (pins,
// stars, folders, hidden and locked chats). None of this is sent anywhere: other apps and
// the website don't know about it.

/// A person as written into the archive.
public struct StoredPerson: Codable, Hashable, Sendable {
    public var id: Int
    public var name: String
    public var displayName: String?
    public var avatarURL: URL?
    public var actorID: URL?
    public var isLocal: Bool

    public init(_ person: Person) {
        id = person.id
        name = person.name
        displayName = person.displayName
        avatarURL = person.avatarURL
        actorID = person.actorID
        isLocal = person.isLocal
    }

    public var person: Person {
        Person(id: id, name: name, displayName: displayName, avatarURL: avatarURL, actorID: actorID, isLocal: isLocal)
    }
}

/// A private message, with whether it was read, as written into the archive.
public struct StoredMessage: Codable, Hashable, Sendable {
    public var id: Int
    public var content: String
    public var creator: StoredPerson
    public var recipient: StoredPerson
    public var published: Date
    public var updated: Date?
    public var isDeleted: Bool
    public var apID: URL?
    public var isRead: Bool
    /// How the server marks it read: "message" (0.19) or "notification" (1.0), with its id.
    public var readKind: String
    public var readID: Int

    public init?(_ item: InboxItem) {
        guard let message = item.message else { return nil }
        id = message.id
        content = message.content
        creator = StoredPerson(message.creator)
        recipient = StoredPerson(message.recipient)
        published = message.published
        updated = message.updated
        isDeleted = message.isDeleted
        apID = message.apID
        isRead = item.isRead
        switch item.readKey {
        case let .notification(id): readKind = "notification"; readID = id
        case let .message(id): readKind = "message"; readID = id
        case let .reply(id): readKind = "message"; readID = id
        case let .mention(id): readKind = "message"; readID = id
        }
    }

    public var item: InboxItem {
        let message = PrivateMessage(
            id: id, content: content, creator: creator.person, recipient: recipient.person,
            published: published, updated: updated, isDeleted: isDeleted, apID: apID)
        let key: InboxReadKey = readKind == "notification" ? .notification(readID) : .message(readID)
        return InboxItem(kind: .message, content: .message(message), isRead: isRead, published: published, readKey: key)
    }
}

/// A folder of chats the person made.
public struct ChatFolder: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var members: Set<Int>

    public init(id: UUID = UUID(), name: String, members: Set<Int> = []) {
        self.id = id
        self.name = name
        self.members = members
    }
}

/// How the person sorts their chats, by the other person's id.
public struct ChatOrganisation: Codable, Hashable, Sendable {
    /// In the order they were pinned; the first stays on top.
    public var pinned: [Int] = []
    public var starred: Set<Int> = []
    public var muted: Set<Int> = []
    public var archived: Set<Int> = []
    /// Shown only after the secret word is typed into search.
    public var hidden: Set<Int> = []
    /// Asks for Face ID or the passcode before opening.
    public var locked: Set<Int> = []
    public var folders: [ChatFolder] = []

    public init() {}

    public func isPinned(_ id: Int) -> Bool { pinned.contains(id) }

    public mutating func setPinned(_ id: Int, _ on: Bool) {
        pinned.removeAll { $0 == id }
        if on { pinned.append(id) }
    }

    /// A chat's place among the pinned ones, or nil when it is not pinned.
    public func pinOrder(_ id: Int) -> Int? { pinned.firstIndex(of: id) }
}

/// Everything the archive keeps for one account.
public struct ChatArchiveContents: Codable, Sendable {
    public var messages: [StoredMessage] = []
    public var organisation = ChatOrganisation()

    public init(messages: [StoredMessage] = [], organisation: ChatOrganisation = ChatOrganisation()) {
        self.messages = messages
        self.organisation = organisation
    }
}

/// The archive file of one account: AES-GCM with a key that never leaves this phone's
/// Keychain, inside a file iOS also encrypts while the phone is locked. Kept out of backups.
public struct ChatArchive: Sendable {
    public let file: URL
    private let keys: any SecretStore
    private let keyName: String
    /// Where the secret word for this account's hidden chats is kept.
    public let secretName: String

    public init(accountID: String, folder: URL = ChatArchive.folder, keys: any SecretStore = KeychainSecretStore()) {
        // The account id holds the user name; the file is named by its hash instead.
        let stem = Self.stem(for: accountID)
        file = folder.appending(path: "\(stem).chats")
        self.keys = keys
        keyName = Self.keyPrefix + stem
        secretName = Self.secretPrefix + stem
    }

    private static let keyPrefix = "chats.key."
    private static let secretPrefix = "secret."

    private static func stem(for accountID: String) -> String {
        String(SHA256.hash(data: Data(accountID.utf8)).map { String(format: "%02x", $0) }.joined().prefix(32))
    }

    /// Deletes the archives, keys and secret words of every account not in `accountIDs`:
    /// what signing out left behind, or what an older version didn't delete.
    public static func removeAll(except accountIDs: [String], folder: URL = ChatArchive.folder,
                                 keys: any SecretStore = KeychainSecretStore()) {
        let kept = Set(accountIDs.map(stem(for:)))
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "chats" && !kept.contains(file.deletingPathExtension().lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
        for name in keys.names() {
            for prefix in [keyPrefix, secretPrefix] where name.hasPrefix(prefix) {
                if !kept.contains(String(name.dropFirst(prefix.count))) { try? keys.set(nil, for: name) }
            }
        }
    }

    /// Empties the kept messages of these accounts, keeping their pins, folders, hidden
    /// and locked chats: the "keep on this phone" setting and its delete button are for
    /// every account, not only the one in use.
    public static func dropMessages(of accountIDs: [String], folder: URL = ChatArchive.folder,
                                    keys: any SecretStore = KeychainSecretStore()) {
        for id in accountIDs {
            let archive = ChatArchive(accountID: id, folder: folder, keys: keys)
            guard let contents = archive.load(), !contents.messages.isEmpty else { continue }
            try? archive.save(ChatArchiveContents(messages: [], organisation: contents.organisation))
        }
    }

    public static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Chats", directoryHint: .isDirectory)
    }

    public func load() -> ChatArchiveContents? {
        guard let sealed = try? Data(contentsOf: file), let key = existingKey(),
              let box = try? AES.GCM.SealedBox(combined: sealed),
              let plain = try? AES.GCM.open(box, using: key) else { return nil }
        return try? JSONDecoder().decode(ChatArchiveContents.self, from: plain)
    }

    public func save(_ contents: ChatArchiveContents) throws {
        let plain = try JSONEncoder().encode(contents)
        guard let sealed = try AES.GCM.seal(plain, using: try key()).combined else {
            throw CocoaError(.fileWriteUnknown)
        }
        let folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var excluded = URLResourceValues()
        excluded.isExcludedFromBackup = true
        var folderURL = folder
        try? folderURL.setResourceValues(excluded)
        #if os(iOS)
        try sealed.write(to: file, options: [.atomic, .completeFileProtection])
        #else
        try sealed.write(to: file, options: .atomic)
        #endif
    }

    /// Bytes the file takes.
    public var size: Int64 {
        Int64((try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
    }

    /// Deletes the file, its key and the secret word for hidden chats.
    public func remove() {
        try? FileManager.default.removeItem(at: file)
        try? keys.set(nil, for: keyName)
        try? keys.set(nil, for: secretName)
    }

    /// Bytes every account's archive takes on this phone.
    public static func totalSize(in folder: URL = ChatArchive.folder) -> Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.totalFileAllocatedSizeKey])) ?? []
        return files.reduce(0) {
            $0 + Int64((try? $1.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
        }
    }

    private func existingKey() -> SymmetricKey? {
        guard let text = keys.value(for: keyName), let data = Data(base64Encoded: text) else { return nil }
        return SymmetricKey(data: data)
    }

    private func key() throws -> SymmetricKey {
        if let key = existingKey() { return key }
        let key = SymmetricKey(size: .bits256)
        try keys.set(key.withUnsafeBytes { Data($0) }.base64EncodedString(), for: keyName)
        return key
    }
}

/// The secret word that shows hidden chats. Only a slow hash of it is kept (PBKDF2,
/// 200 000 rounds, with a random salt), so the word can't be read back from the phone.
public enum SecretWord {
    public static let rounds: UInt32 = 200_000

    /// Spaces at the ends and letter case don't matter.
    public static func normalised(_ word: String) -> String {
        word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// `salt:hash`, both base64.
    public static func record(for word: String) -> String {
        var salt = Data(count: 16)
        _ = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        return salt.base64EncodedString() + ":" + derive(normalised(word), salt: salt).base64EncodedString()
    }

    public static func matches(_ word: String, record: String) -> Bool {
        let parts = record.split(separator: ":").map(String.init)
        guard parts.count == 2, let salt = Data(base64Encoded: parts[0]),
              let expected = Data(base64Encoded: parts[1]) else { return false }
        let actual = derive(normalised(word), salt: salt)
        // Compared in full, not stopping at the first difference.
        guard actual.count == expected.count else { return false }
        return zip(actual, expected).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    private static func derive(_ word: String, salt: Data) -> Data {
        let password = Array(word.utf8).map { Int8(bitPattern: $0) }
        var out = Data(count: 32)
        out.withUnsafeMutableBytes { outBytes in
            salt.withUnsafeBytes { saltBytes in
                _ = CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2), password, password.count,
                    saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds,
                    outBytes.bindMemory(to: UInt8.self).baseAddress, 32)
            }
        }
        return out
    }
}

/// Small secrets kept by name.
public protocol SecretStore: Sendable {
    func value(for name: String) -> String?
    func set(_ value: String?, for name: String) throws
    /// Every name a value is kept under.
    func names() -> [String]
}

/// The phone's Keychain, readable only on this device while it is unlocked.
public struct KeychainSecretStore: SecretStore {
    public let service: String

    public init(service: String = "me.arifcinartekin.openlemmy.chats") {
        self.service = service
    }

    private func query(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: name]
    }

    public func value(for name: String) -> String? {
        var q = query(name)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func set(_ value: String?, for name: String) throws {
        SecItemDelete(query(name) as CFDictionary)
        guard let value else { return }
        var item = query(name)
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    public func names() -> [String] {
        storedNames(service: service)
    }
}

/// Keeps secrets in memory, for tests.
public final class MemorySecretStore: SecretStore, @unchecked Sendable {
    private var values: [String: String] = [:]
    private let lock = NSLock()

    public init() {}

    public func value(for name: String) -> String? {
        lock.withLock { values[name] }
    }

    public func set(_ value: String?, for name: String) throws {
        lock.withLock { values[name] = value }
    }

    public func names() -> [String] {
        lock.withLock { Array(values.keys) }
    }
}
