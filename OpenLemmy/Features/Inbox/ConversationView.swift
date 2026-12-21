import SwiftUI
import OpenLemmyKit

/// Private messages with one person, as a chat.
struct ConversationView: View {
    static let messageLimit = 10_000

    let person: Person

    @Environment(AppModel.self) private var app
    @AppStorage(AppAccent.key) private var accentHex = ""
    @Environment(\.openRoute) private var openRoute
    /// The Messages tab's chats, kept up to date with what happens here.
    @Environment(ChatsModel.self) private var chats: ChatsModel?
    /// Newest first, as the server sends them.
    @State private var items: [InboxItem] = []
    @State private var cursor: String?
    @State private var isLoading = false
    @State private var hasLoaded = false
    @State private var loadError: String?

    @State private var draft = ""
    @State private var editing: PrivateMessage?
    @State private var isSending = false
    @State private var error: String?
    @State private var reporting: ReportTarget?
    @State private var blocking: BlockTarget?
    @State private var deleting: PrivateMessage?
    @FocusState private var isComposerFocused: Bool

    private var myID: Int { app.me?.person.id ?? -1 }
    private var isBlocked: Bool { app.isBlocked(person) }
    private var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSend: Bool {
        !trimmed.isEmpty && !isSending && trimmed != editing?.content && draft.count <= Self.messageLimit
    }

    /// Oldest first, for reading top to bottom. The same message can come in twice
    /// (sent here, then loaded), so keep the first of each.
    private var messages: [(item: InboxItem, message: PrivateMessage)] {
        var seen = Set<Int>()
        return items.reversed().compactMap { item in
            guard let message = item.message, seen.insert(message.id).inserted else { return nil }
            return (item, message)
        }
    }

    var body: some View {
        ScrollView {
            // Not lazy: long messages made the lazy stack guess heights wrong, and the
            // bottom anchor then landed past the content, showing an empty screen.
            VStack(spacing: 6) {
                if cursor != nil {
                    Button("Load earlier messages") { Task { await load(more: true) } }
                        .font(.footnote)
                        .disabled(isLoading)
                        .padding(.vertical, 8)
                }
                if isLoading, items.isEmpty {
                    ProgressView().padding(.top, 40)
                } else if let loadError, items.isEmpty {
                    ContentUnavailableView("Couldn't load messages", systemImage: "exclamationmark.triangle", description: Text(loadError))
                } else if hasLoaded, items.isEmpty {
                    ContentUnavailableView(
                        "Start a conversation",
                        systemImage: "envelope",
                        description: Text("Messages on Lemmy are not end-to-end encrypted. Admins of both instances can read them.")
                    )
                    .padding(.top, 40)
                }
                ForEach(messages, id: \.message.id) { entry in
                    bubble(entry.message)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .defaultScrollAnchor(.bottom)
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) { composer }
        .navigationTitle(person.displayName ?? person.name)
        .navigationBarTitleDisplayMode(.inline)
        // Like Messages: the field sits at the bottom, without the tab bar under it.
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                header
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("View profile", systemImage: "person.crop.circle") { openRoute(.person(person)) }
                    if !isBlocked {
                        Button("Block u/\(person.name)", systemImage: "person.slash", role: .destructive) { blocking = .person(person) }
                    }
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
            }
        }
        .task(id: app.sessionID) { await load(more: false) }
        .refreshable { await load(more: false) }
        .sheet(item: $reporting) { ReportSheet(target: $0) }
        .blockConfirmation($blocking, app: app) { error = $0 }
        .alert("Something went wrong", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    // MARK: Header

    /// Their picture, tucked in at the start of a capsule with their name and, fainter,
    /// their instance. Tapping it opens their profile.
    private var header: some View {
        Button { openRoute(.person(person)) } label: {
            HStack(spacing: -12) {
                AvatarView(url: person.avatarURL, name: person.name, size: 36)
                    .overlay(Circle().strokeBorder(Color.plainBackground, lineWidth: 2))
                    .zIndex(1)
                VStack(alignment: .leading, spacing: 0) {
                    Text(person.displayName ?? person.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if let host = person.actorID?.host() {
                        Text(verbatim: host)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.leading, 18)
                .padding(.trailing, 14)
                .padding(.vertical, 4)
                .background(Color(.secondarySystemBackground), in: Capsule())
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the profile")
    }

    // MARK: Bubbles

    private func bubble(_ message: PrivateMessage) -> some View {
        let isMine = message.creator.id == myID
        return HStack {
            if isMine { Spacer(minLength: 48) }
            VStack(alignment: isMine ? .trailing : .leading, spacing: 2) {
                Group {
                    if message.isDeleted {
                        Text("Message deleted").italic()
                            .foregroundStyle(isMine ? AppAccent.onAccent(accentHex).opacity(0.8) : .secondary)
                    } else {
                        MarkdownView(message.content, fillsWidth: false)
                            .foregroundStyle(isMine ? AppAccent.onAccent(accentHex) : .primary)
                            .tint(isMine ? AppAccent.onAccent(accentHex) : Color.accentColor)
                            .textSelection(.enabled)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    isMine ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color(.secondarySystemBackground)),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                )
                .contextMenu { menu(for: message, isMine: isMine) }

                HStack(spacing: 4) {
                    Text(message.published.shortAge)
                    if message.updated != nil, !message.isDeleted { Text("· edited") }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
            }
            if !isMine { Spacer(minLength: 48) }
        }
        .confirmationDialog(
            "Delete this message?", isPresented: deleteBinding(for: message), titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) { delete(message) }
        } message: {
            Text("It's removed for both of you. Copies on other instances may take a while to go.")
        }
    }

    @ViewBuilder
    private func menu(for message: PrivateMessage, isMine: Bool) -> some View {
        if !message.isDeleted {
            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = message.content }
        }
        if isMine, !message.isDeleted {
            Button("Edit", systemImage: "pencil") {
                editing = message
                draft = message.content
                isComposerFocused = true
            }
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = message }
        } else if !isMine {
            Divider()
            Button("Report", systemImage: "flag", role: .destructive) { reporting = .message(message) }
            if !isBlocked {
                Button("Block u/\(person.name)", systemImage: "person.slash", role: .destructive) { blocking = .person(person) }
            }
        }
    }

    private func deleteBinding(for message: PrivateMessage) -> Binding<Bool> {
        Binding(get: { deleting?.id == message.id }, set: { if !$0 { deleting = nil } })
    }

    // MARK: Composer

    @ViewBuilder
    private var composer: some View {
        VStack(spacing: 6) {
            if isBlocked {
                Text("You blocked u/\(person.name). Unblock them in Settings → Content → Blocked to message them.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            } else {
                if editing != nil {
                    HStack {
                        Label("Editing message", systemImage: "pencil").font(.caption)
                        Spacer()
                        Button("Cancel") {
                            self.editing = nil
                            draft = ""
                        }
                        .font(.caption)
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                }
                HStack(alignment: .bottom, spacing: 8) {
                    if editing == nil {
                        AttachButton(offersLemmingCard: true) { attachment in
                            let gap = draft.isEmpty || draft.hasSuffix("\n") ? "" : "\n"
                            draft += gap + attachment.markdown
                            isComposerFocused = true
                        }
                        .padding(8)
                        .glassBackground(in: Circle())
                    }
                    TextField("Message", text: $draft, axis: .vertical)
                        .lineLimit(1...6)
                        .focused($isComposerFocused)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .glassBackground(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    Button(action: send) {
                        Group {
                            if isSending {
                                ProgressView()
                            } else {
                                Image(systemName: editing == nil ? "arrow.up.circle.fill" : "checkmark.circle.fill")
                                    .font(.system(size: 32))
                            }
                        }
                        .frame(width: 36, height: 36)
                    }
                    .disabled(!canSend)
                    .accessibilityLabel(editing == nil ? "Send" : "Save")
                }
                .padding(.horizontal, 12)
                if draft.count > Self.messageLimit {
                    Text("Messages can be up to \(Self.messageLimit) characters.")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .padding(.vertical, 8)
    }

    // MARK: Actions

    private func load(more: Bool) async {
        guard let client = app.client, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let page = try await client.conversation(with: person.id, cursor: more ? cursor : nil)
            if more {
                let known = Set(items.compactMap { $0.message?.id })
                items += page.items.filter { !known.contains($0.message?.id ?? -1) }
            } else {
                items = page.items
            }
            cursor = page.nextCursor
            loadError = nil
            hasLoaded = true
            chats?.merge(page.items)
            await markIncomingRead()
        } catch {
            loadError = error.shownMessage
            hasLoaded = true
        }
    }

    /// Opening the chat reads what they sent you.
    private func markIncomingRead() async {
        guard let client = app.client else { return }
        let unread = items.filter { !$0.isRead && $0.message?.creator.id == person.id }
        var marked = 0
        for item in unread {
            do {
                try await client.markRead(item.readKey, true)
                if let index = items.firstIndex(where: { $0.id == item.id }) { items[index].isRead = true }
                marked += 1
            } catch {
                break // Leave the rest unread; the inbox still shows them.
            }
        }
        if marked > 0 {
            app.noteRead(marked)
            chats?.noteOpened(person.id)
        }
    }

    private func send() {
        guard canSend, let client = app.client else { return }
        let text = trimmed
        let editingMessage = editing
        isSending = true
        Task {
            defer { isSending = false }
            do {
                if let editingMessage {
                    let updated = try await client.editMessage(id: editingMessage.id, content: text)
                    replace(updated)
                    editing = nil
                } else {
                    let sent = try await client.sendMessage(to: person.id, content: text)
                    chats?.noteMessageChanged(sent)
                    items.insert(
                        InboxItem(kind: .message, content: .message(sent), isRead: true, published: sent.published, readKey: .message(sent.id)),
                        at: 0
                    )
                }
                draft = ""
            } catch {
                self.error = error.shownMessage
            }
        }
    }

    private func delete(_ message: PrivateMessage) {
        guard let client = app.client else { return }
        Task {
            do {
                replace(try await client.deleteMessage(id: message.id, true))
            } catch {
                self.error = error.shownMessage
            }
        }
    }

    private func replace(_ message: PrivateMessage) {
        chats?.noteMessageChanged(message)
        for index in items.indices where items[index].message?.id == message.id {
            items[index].content = .message(message)
        }
    }
}
