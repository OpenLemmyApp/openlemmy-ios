import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Chats kept on the device")
struct ChatArchiveTests {
    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "chats-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    private func item(id: Int, from: Int, to: Int, read: Bool = false) -> InboxItem {
        let message = PrivateMessage(
            id: id, content: "hello \(id)",
            creator: Person(id: from, name: "p\(from)", actorID: URL(string: "https://a.example/u/p\(from)")),
            recipient: Person(id: to, name: "p\(to)"),
            published: Date(timeIntervalSince1970: TimeInterval(id)))
        return InboxItem(kind: .message, content: .message(message), isRead: read,
                         published: message.published, readKey: .notification(id * 10))
    }

    @Test func droppingMessagesKeepsOrganisation() throws {
        let keys = MemorySecretStore()
        let place = folder()
        var organisation = ChatOrganisation()
        organisation.locked = [2]
        organisation.folders = [ChatFolder(name: "Work", members: [2])]
        let messages = [item(id: 1, from: 2, to: 1)].compactMap(StoredMessage.init)
        for id in ["me@a.example", "you@b.example"] {
            try ChatArchive(accountID: id, folder: place, keys: keys)
                .save(ChatArchiveContents(messages: messages, organisation: organisation))
        }
        ChatArchive.dropMessages(of: ["me@a.example", "you@b.example", "never@c.example"], folder: place, keys: keys)
        for id in ["me@a.example", "you@b.example"] {
            let loaded = try #require(ChatArchive(accountID: id, folder: place, keys: keys).load())
            #expect(loaded.messages.isEmpty)
            #expect(loaded.organisation == organisation)
        }
        // An account with nothing kept gets no file.
        #expect(!FileManager.default.fileExists(atPath: ChatArchive(accountID: "never@c.example", folder: place, keys: keys).file.path))
    }

    @Test func roundTripsEncrypted() throws {
        let keys = MemorySecretStore()
        let archive = ChatArchive(accountID: "me@a.example", folder: folder(), keys: keys)
        var organisation = ChatOrganisation()
        organisation.setPinned(2, true)
        organisation.hidden = [3]
        organisation.folders = [ChatFolder(name: "Work", members: [2])]
        let contents = ChatArchiveContents(messages: [item(id: 1, from: 2, to: 1)].compactMap(StoredMessage.init),
                                           organisation: organisation)
        try archive.save(contents)

        // The words are not readable in the file.
        let raw = try Data(contentsOf: archive.file)
        #expect(raw.range(of: Data("hello 1".utf8)) == nil)
        #expect(raw.range(of: Data("Work".utf8)) == nil)

        let loaded = try #require(archive.load())
        #expect(loaded.organisation == organisation)
        let back = try #require(loaded.messages.first?.item)
        #expect(back.message?.content == "hello 1")
        #expect(back.message?.creator.host == "a.example")
        #expect(back.readKey == .notification(10))
        #expect(!back.isRead)
    }

    @Test func fileNameHidesTheAccount() {
        let archive = ChatArchive(accountID: "someone@a.example", folder: folder(), keys: MemorySecretStore())
        #expect(!archive.file.lastPathComponent.contains("someone"))
    }

    @Test func removingLosesTheKey() throws {
        let keys = MemorySecretStore()
        let archive = ChatArchive(accountID: "me", folder: folder(), keys: keys)
        try archive.save(ChatArchiveContents())
        archive.remove()
        #expect(archive.load() == nil)
        #expect(!FileManager.default.fileExists(atPath: archive.file.path()))
    }

    @Test func removingAlsoForgetsTheSecretWord() throws {
        let keys = MemorySecretStore()
        let archive = ChatArchive(accountID: "me", folder: folder(), keys: keys)
        try archive.save(ChatArchiveContents())
        try keys.set("record", for: archive.secretName)
        archive.remove()
        #expect(keys.names().isEmpty)
    }

    @Test func removesWhatRemovedAccountsLeft() throws {
        let place = folder()
        let keys = MemorySecretStore()
        let kept = ChatArchive(accountID: "kept@a.example", folder: place, keys: keys)
        let gone = ChatArchive(accountID: "gone@a.example", folder: place, keys: keys)
        try kept.save(ChatArchiveContents())
        try gone.save(ChatArchiveContents())
        try keys.set("record", for: kept.secretName)
        try keys.set("record", for: gone.secretName)
        // A key whose file is already gone, and a stranger that isn't ours to delete.
        try keys.set("key", for: "chats.key.0123456789abcdef0123456789abcdef")
        try keys.set("other", for: "something.else")
        let stranger = place.appending(path: "notes.txt")
        try Data("x".utf8).write(to: stranger)

        ChatArchive.removeAll(except: ["kept@a.example"], folder: place, keys: keys)

        #expect(kept.load() != nil)
        #expect(keys.value(for: kept.secretName) != nil)
        #expect(!FileManager.default.fileExists(atPath: gone.file.path()))
        #expect(keys.value(for: gone.secretName) == nil)
        #expect(keys.value(for: "chats.key.0123456789abcdef0123456789abcdef") == nil)
        #expect(keys.value(for: "something.else") == "other")
        #expect(FileManager.default.fileExists(atPath: stranger.path()))
        #expect(gone.load() == nil)
    }

    @Test func anotherKeyCannotRead() throws {
        let place = folder()
        try ChatArchive(accountID: "me", folder: place, keys: MemorySecretStore()).save(ChatArchiveContents())
        #expect(ChatArchive(accountID: "me", folder: place, keys: MemorySecretStore()).load() == nil)
    }

    @Test func secretWord() {
        let record = SecretWord.record(for: "  Blue Moon ")
        #expect(!record.contains("moon"))
        #expect(SecretWord.matches("blue moon", record: record))
        #expect(!SecretWord.matches("blue", record: record))
        #expect(SecretWord.record(for: "x") != SecretWord.record(for: "x"), "a new salt each time")
    }

    @Test func pinsKeepTheirOrder() {
        var organisation = ChatOrganisation()
        organisation.setPinned(5, true)
        organisation.setPinned(7, true)
        organisation.setPinned(5, false)
        organisation.setPinned(5, true)
        #expect(organisation.pinned == [7, 5])
        #expect(organisation.pinOrder(7) == 0)
    }

    @Test func unreadSplit() {
        #expect(UnreadCounts(total: 7, messages: 3).notifications == 4)
        #expect(UnreadCounts(total: 2).notifications == 2)
    }
}
