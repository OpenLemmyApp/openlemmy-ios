import Foundation

/// A post or comment the user started and did not send, kept on this device.
public struct SavedDraft: Codable, Sendable, Hashable, Identifiable {
    public enum Target: Codable, Sendable, Hashable {
        /// A new post. One per account: starting another post picks it up again.
        case post
        /// A reply to a post (`parentID` nil) or to a comment.
        case comment(postID: Int, parentID: Int?)
    }

    /// An image uploaded for the draft, kept so it can be deleted with the draft.
    public struct Image: Codable, Sendable, Hashable {
        public var url: URL
        public var filename: String
        public var deleteToken: String?

        public init(_ image: UploadedImage) {
            url = image.url
            filename = image.filename
            deleteToken = image.deleteToken
        }

        public var uploaded: UploadedImage { UploadedImage(url: url, filename: filename, deleteToken: deleteToken) }
    }

    public var accountID: String
    public var target: Target
    /// What it answers or where it goes, shown in the list of drafts: a post's title, the
    /// start of a comment, or a community's name.
    public var context: String
    public var title: String
    public var link: String
    public var body: String
    public var isNSFW: Bool
    public var altText: String
    public var communityID: Int?
    public var image: Image?
    public var updated: Date

    public var id: String { Self.key(accountID: accountID, target: target) }

    public static func key(accountID: String, target: Target) -> String {
        switch target {
        case .post: "\(accountID)|post"
        case let .comment(postID, parentID): "\(accountID)|comment|\(postID)|\(parentID.map(String.init) ?? "-")"
        }
    }

    public init(
        accountID: String, target: Target, context: String = "", title: String = "", link: String = "",
        body: String = "", isNSFW: Bool = false, altText: String = "", communityID: Int? = nil,
        image: Image? = nil, updated: Date = .now
    ) {
        self.accountID = accountID
        self.target = target
        self.context = context
        self.title = title
        self.link = link
        self.body = body
        self.isNSFW = isNSFW
        self.altText = altText
        self.communityID = communityID
        self.image = image
        self.updated = updated
    }

    /// Nothing worth keeping: only blank text and no image.
    public var isEmpty: Bool {
        image == nil && [title, link, body].allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

/// Drafts in one file in Application Support. The file is encrypted while the phone is
/// locked (complete file protection) and left out of backups, since drafts can hold text
/// the user chose not to send.
public final class DraftStore: @unchecked Sendable {
    /// Oldest drafts beyond this are dropped.
    public static let limit = 100

    private let fileURL: URL
    private let lock = NSLock()
    private var drafts: [String: SavedDraft]

    public init(fileURL: URL) {
        self.fileURL = fileURL
        let data = try? Data(contentsOf: fileURL)
        let list = data.flatMap { try? JSONDecoder.drafts.decode([SavedDraft].self, from: $0) } ?? []
        drafts = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { $0.updated > $1.updated ? $0 : $1 })
    }

    /// Application Support/Drafts.json.
    public static func standard() -> DraftStore {
        let folder = (try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )) ?? FileManager.default.temporaryDirectory
        return DraftStore(fileURL: folder.appending(path: "Drafts.json"))
    }

    public func draft(accountID: String, target: SavedDraft.Target) -> SavedDraft? {
        lock.withLock { drafts[SavedDraft.key(accountID: accountID, target: target)] }
    }

    /// The account's drafts, newest first.
    public func drafts(accountID: String) -> [SavedDraft] {
        lock.withLock { drafts.values.filter { $0.accountID == accountID } }
            .sorted { $0.updated > $1.updated }
    }

    /// Keeps the draft, or removes it when it is empty.
    public func save(_ draft: SavedDraft) {
        lock.withLock {
            if draft.isEmpty {
                drafts[draft.id] = nil
            } else {
                drafts[draft.id] = draft
                if drafts.count > Self.limit {
                    let oldest = drafts.values.sorted { $0.updated < $1.updated }.prefix(drafts.count - Self.limit)
                    for old in oldest { drafts[old.id] = nil }
                }
            }
            write()
        }
    }

    public func remove(accountID: String, target: SavedDraft.Target) {
        lock.withLock {
            guard drafts.removeValue(forKey: SavedDraft.key(accountID: accountID, target: target)) != nil else { return }
            write()
        }
    }

    /// Forgets every draft of an account, for example when it signs out.
    public func removeAll(accountID: String) {
        lock.withLock {
            let before = drafts.count
            drafts = drafts.filter { $0.value.accountID != accountID }
            if drafts.count != before { write() }
        }
    }

    private func write() {
        let list = drafts.values.sorted { $0.updated > $1.updated }
        if list.isEmpty {
            try? FileManager.default.removeItem(at: fileURL)
            return
        }
        guard let data = try? JSONEncoder.drafts.encode(list) else { return }
        #if os(iOS)
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        #else
        try? data.write(to: fileURL, options: .atomic)
        #endif
        var url = fileURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}

private extension JSONEncoder {
    static var drafts: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

private extension JSONDecoder {
    static var drafts: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
