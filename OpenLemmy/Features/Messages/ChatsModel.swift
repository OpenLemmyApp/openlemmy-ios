import Foundation
import LocalAuthentication
import Observation
import OpenLemmyKit

/// Choices about the Messages tab, kept on this phone.
enum MessagesPrefs {
    /// Face ID, Touch ID or the passcode before the Messages tab shows anything.
    static let lockKey = "messages.lock"
    /// Keep a copy of the messages on this phone, so search finds older ones. On by default.
    static let keepKey = "messages.keepOnDevice"

    static var keepsOnDevice: Bool {
        UserDefaults.standard.object(forKey: keepKey) as? Bool ?? true
    }
}

/// Every private message of the signed-in account, put into chats, and the way the person
/// sorts them. The messages come from the server; pins, stars, folders, muting, archiving,
/// hiding and locking exist only on this phone.
@MainActor
@Observable
final class ChatsModel {
    /// How many pages a full download reads at most.
    static let maxPages = 100

    private(set) var items: [InboxItem] = []
    private(set) var organisation = ChatOrganisation()
    private(set) var isSyncing = false
    private(set) var hasSynced = false
    /// The whole history has been read from the server (within `maxPages`).
    private(set) var hasEverything = false
    private(set) var error: String?
    /// Hidden chats show until the app goes to the background.
    private(set) var revealsHidden = false
    /// Face ID passed for the tab, or for these locked chats, since the app came forward.
    private(set) var isUnlocked = false
    private(set) var unlockedChats: Set<Int> = []

    private var accountID: String?
    private var archive: ChatArchive?
    private var byID: [Int: InboxItem] = [:]
    private let secrets = KeychainSecretStore()

    // MARK: Account

    /// Reads what this phone kept for the account. Nothing is kept for guests.
    func activate(accountID: String?) {
        guard accountID != self.accountID else { return }
        self.accountID = accountID
        items = []
        byID = [:]
        organisation = ChatOrganisation()
        wantsEverything = false
        lastRead = nil
        hasSynced = false
        hasEverything = false
        error = nil
        revealsHidden = false
        isUnlocked = false
        unlockedChats = []
        guard let accountID else { archive = nil; return }
        let archive = ChatArchive(accountID: accountID)
        self.archive = archive
        if let saved = archive.load() {
            organisation = saved.organisation
            merge(saved.messages.map(\.item), fromServer: false)
        }
    }

    /// The app went to the background: hidden chats go away and locks close again.
    func appLeft() {
        revealsHidden = false
        isUnlocked = false
        unlockedChats = []
    }

    // MARK: Loading

    /// Reads the newest page, or with `everything` the whole history, and keeps it.
    func refresh(using client: (any LemmyClient)?, everything: Bool) async {
        guard let client, client.isAuthenticated else { return }
        guard !isSyncing else {
            // A full download asked for while a short one runs follows right after it.
            if everything { wantsEverything = true }
            return
        }
        isSyncing = true
        await read(using: client, everything: everything)
        while wantsEverything && !Task.isCancelled {
            wantsEverything = false
            await read(using: client, everything: true)
        }
        isSyncing = false
    }

    private var wantsEverything = false
    /// When the newest page was last read, so coming back to the tab reads it again only
    /// after a while.
    private var lastRead: Date?

    /// Reads the newest page again when it is older than half a minute. The server sends
    /// each person as they are now, so changed names and pictures show without a new message.
    func refreshIfStale(using client: (any LemmyClient)?) async {
        if let lastRead, Date.now.timeIntervalSince(lastRead) < 30 { return }
        await refresh(using: client, everything: false)
    }

    private func read(using client: any LemmyClient, everything: Bool) async {
        let account = accountID
        var cursor: String?
        var pages = 0
        do {
            repeat {
                let page = try await client.inbox(.messages, unreadOnly: false, cursor: cursor)
                // The account changed while this page was on its way: it isn't theirs.
                guard accountID == account else { return }
                merge(page.items, fromServer: true)
                cursor = page.nextCursor
                pages += 1
            } while everything && cursor != nil && pages < Self.maxPages
            if everything { hasEverything = cursor == nil }
            lastRead = .now
            hasSynced = true
            error = nil
            save()
        } catch {
            guard !(error is CancellationError) else { return }
            self.error = error.shownMessage
            hasSynced = true
        }
    }

    /// Messages a chat screen loaded, sent, edited or deleted.
    func merge(_ new: [InboxItem], fromServer: Bool = true) {
        var changed = false
        for item in new {
            guard let message = item.message else { continue }
            if let old = byID[message.id] {
                var updated = item
                // Read here but not yet on the server: keep it read.
                if old.isRead { updated.isRead = true }
                if updated != old { byID[message.id] = updated; changed = true }
            } else {
                byID[message.id] = item
                changed = true
            }
        }
        guard changed else { return }
        items = byID.values.sorted { $0.published > $1.published }
        if !fromServer { return }
        save()
    }

    func noteMessageChanged(_ message: PrivateMessage) {
        let readKey = byID[message.id]?.readKey ?? .message(message.id)
        merge([InboxItem(kind: .message, content: .message(message), isRead: true, published: message.published, readKey: readKey)])
    }

    /// The chat screen marked their messages read.
    func noteOpened(_ personID: Int) {
        var changed = false
        for (id, item) in byID where !item.isRead && item.message?.creator.id == personID {
            byID[id]?.isRead = true
            changed = true
        }
        if changed {
            items = byID.values.sorted { $0.published > $1.published }
            save()
        }
    }

    // MARK: Chats

    func conversations(me: Int) -> [Conversation] {
        Conversation.group(items, me: me)
    }

    /// Pinned first, in pin order; then newest first.
    func sorted(_ chats: [Conversation]) -> [Conversation] {
        chats.sorted { a, b in
            switch (organisation.pinOrder(a.id), organisation.pinOrder(b.id)) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return (a.latest?.published ?? .distantPast) > (b.latest?.published ?? .distantPast)
            }
        }
    }

    /// Chats with something unread, for the tab badge. Hidden, muted and archived chats
    /// are left out, so the badge never gives a hidden chat away.
    func unreadCount(me: Int) -> Int {
        conversations(me: me).filter { chat in
            chat.hasUnread && !organisation.hidden.contains(chat.id)
                && !organisation.muted.contains(chat.id) && !organisation.archived.contains(chat.id)
        }.count
    }

    func isVisible(_ id: Int) -> Bool {
        revealsHidden || !organisation.hidden.contains(id)
    }

    // MARK: Sorting chats (this phone only)

    func change(_ apply: (inout ChatOrganisation) -> Void) {
        apply(&organisation)
        save()
    }

    func addFolder(named name: String, with id: Int?) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        change { $0.folders.append(ChatFolder(name: trimmed, members: id.map { [$0] } ?? [])) }
    }

    // MARK: Hidden chats

    /// Named after the archive file, which is a hash of the account, not its name.
    private var secretName: String? {
        archive.map { "secret." + $0.file.deletingPathExtension().lastPathComponent }
    }

    var hasSecretWord: Bool {
        guard let secretName else { return false }
        return secrets.value(for: secretName) != nil
    }

    func setSecretWord(_ word: String?) throws {
        guard let secretName else { return }
        if let word, !SecretWord.normalised(word).isEmpty {
            try secrets.set(SecretWord.record(for: word), for: secretName)
        } else {
            try secrets.set(nil, for: secretName)
            // Without a word nothing could show them again.
            change { $0.hidden = [] }
            revealsHidden = false
        }
    }

    /// True when `word` is the secret word; the hidden chats then show.
    func reveal(with word: String) async -> Bool {
        guard let secretName, let record = secrets.value(for: secretName) else { return false }
        let matches = await Task.detached(priority: .userInitiated) {
            SecretWord.matches(word, record: record)
        }.value
        if matches { revealsHidden = true }
        return matches
    }

    func concealHidden() { revealsHidden = false }

    // MARK: Locks

    /// Face ID, Touch ID or the passcode. True when it passed, or when the phone has no passcode
    /// (then nothing can be locked, and the settings say so).
    static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return true }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    func unlockTab() async {
        if await Self.authenticate(reason: String(localized: "Unlock your messages")) { isUnlocked = true }
    }

    /// Asks for Face ID when the chat is locked and not opened since the app came forward.
    func mayOpen(_ id: Int) async -> Bool {
        guard organisation.locked.contains(id), !unlockedChats.contains(id) else { return true }
        guard await Self.authenticate(reason: String(localized: "Open this chat")) else { return false }
        unlockedChats.insert(id)
        return true
    }

    // MARK: Storage

    private func save() {
        guard let archive else { return }
        let kept = MessagesPrefs.keepsOnDevice ? items.compactMap(StoredMessage.init) : []
        try? archive.save(ChatArchiveContents(messages: kept, organisation: organisation))
    }

    /// Writes again, after the "keep on this phone" switch changed.
    func storageChoiceChanged() { save() }

    /// Bytes the kept messages of every account take.
    static var storedSize: Int64 { ChatArchive.totalSize() }

    /// Drops the copy on this phone. Pins, folders, hidden and locked chats stay.
    func deleteDownloaded() {
        items = []
        byID = [:]
        hasEverything = false
        hasSynced = false
        guard let archive else { return }
        try? archive.save(ChatArchiveContents(messages: [], organisation: organisation))
    }
}
