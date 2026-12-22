import Foundation
import Observation
import OpenLemmyKit

/// One inbox list: the chosen filter, its pages, and read state changes.
@MainActor
@Observable
final class InboxModel {
    var filter: InboxFilter = .notifications
    var unreadOnly = false

    private(set) var items: [InboxItem] = []
    private(set) var isLoading = false
    private(set) var hasLoaded = false
    private(set) var error: String?

    private var cursor: String?
    private var reachedEnd = false
    /// Bumped on every reload so an older, slower page can't land in a newer list.
    private var generation = 0

    func reload(using client: (any LemmyClient)?) async {
        generation += 1
        let current = generation
        cursor = nil
        reachedEnd = false
        error = nil
        isLoading = true
        defer { if current == generation { isLoading = false } }
        guard let client else { return }
        do {
            let page = try await client.inbox(filter, unreadOnly: unreadOnly, cursor: nil)
            guard current == generation else { return }
            items = page.items
            cursor = page.nextCursor
            reachedEnd = page.nextCursor == nil
            hasLoaded = true
        } catch {
            guard current == generation, !(error is CancellationError) else { return }
            self.error = error.shownMessage
            hasLoaded = true
        }
    }

    func loadMoreIfNeeded(current item: InboxItem, using client: (any LemmyClient)?) async {
        guard let client, !isLoading, !reachedEnd, let cursor,
              items.suffix(5).contains(where: { $0.id == item.id }) else { return }
        let current = generation
        isLoading = true
        defer { if current == generation { isLoading = false } }
        do {
            let page = try await client.inbox(filter, unreadOnly: unreadOnly, cursor: cursor)
            guard current == generation else { return }
            let known = Set(items.map(\.id))
            items += page.items.filter { !known.contains($0.id) }
            self.cursor = page.nextCursor
            reachedEnd = page.nextCursor == nil || page.items.isEmpty
        } catch {
            guard current == generation else { return }
            self.error = error.shownMessage
        }
    }

    /// Changes read state here first, then on the server; puts it back if the server says no.
    /// Returns how many items changed from unread to read, for the badge.
    @discardableResult
    func setRead(_ keys: [InboxReadKey], _ read: Bool, using client: (any LemmyClient)?) async throws -> Int {
        guard let client else { return 0 }
        let changing = keys.filter { key in items.contains { $0.id == key && $0.isRead != read } }
        apply(changing, read: read)
        do {
            for key in changing { try await client.markRead(key, read) }
        } catch {
            apply(changing, read: !read)
            throw error
        }
        return read ? changing.count : -changing.count
    }

    /// Marks every unread notification in this list read, not only the pages loaded so far,
    /// and leaves private messages alone: the server's own "mark all read" would mark those
    /// too. Returns how many changed, for the badge.
    func markNotificationsRead(using client: (any LemmyClient)?) async throws -> Int {
        guard let client else { return 0 }
        var keys: [InboxReadKey] = []
        var next: String?
        // Gather first, then mark: marking while paging through "unread only" would move the
        // pages under the cursor. Twenty pages is far more than anyone leaves unread.
        for _ in 0..<20 {
            let page = try await client.inbox(filter, unreadOnly: true, cursor: next)
            keys += page.items.filter { $0.message == nil && !$0.isRead }.map(\.id)
            next = page.nextCursor
            if next == nil || page.items.isEmpty { break }
        }
        var marked = 0
        for key in Set(keys) {
            try await client.markRead(key, true)
            marked += 1
            if let index = items.firstIndex(where: { $0.id == key }) { items[index].isRead = true }
        }
        if unreadOnly { items.removeAll { $0.isRead } }
        return marked
    }

    /// The chat screen marks incoming messages from this person read; mirror that here
    /// so the list does not keep showing them as unread.
    func noteConversationOpened(with personID: Int) {
        for index in items.indices where items[index].message?.creator.id == personID {
            items[index].isRead = true
        }
        if unreadOnly { items.removeAll { $0.message?.creator.id == personID } }
    }

    /// A message was sent, edited or deleted in a chat: show that here too.
    func noteMessageChanged(_ message: PrivateMessage) {
        var found = false
        for index in items.indices where items[index].message?.id == message.id {
            items[index].content = .message(message)
            found = true
        }
        guard !found, filter == .all || filter == .messages, !unreadOnly else { return }
        items.insert(
            InboxItem(kind: .message, content: .message(message), isRead: true,
                      published: message.published, readKey: .message(message.id)),
            at: 0)
    }

    private func apply(_ keys: [InboxReadKey], read: Bool) {
        for index in items.indices where keys.contains(items[index].id) {
            items[index].isRead = read
        }
    }
}
