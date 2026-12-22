import SwiftUI
import OpenLemmyKit

/// The Messages tab: chats with one person each, newest first, with pins, folders and search.
struct MessagesView: View {
    @Environment(AppModel.self) private var app
    @Environment(ChatsModel.self) private var chats
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(MessagesPrefs.lockKey) private var locksTab = false
    @State private var path: [HomeRoute] = []
    @State private var query = ""
    @State private var filter: ChatFilter = .all
    @State private var showsSettings = false
    @State private var showsNewChat = false
    @State private var namingFolderFor: Int??
    @State private var folderName = ""
    @State private var notice: String?

    private var isSignedIn: Bool { app.client?.isAuthenticated == true }
    private var myID: Int { app.me?.person.id ?? -1 }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if !isSignedIn {
                    ContentUnavailableView {
                        Label("Your messages", systemImage: "paperplane")
                    } description: {
                        Text("Sign in to send and read private messages.")
                    } actions: {
                        Button("Sign in") { app.isSignInSheetShown = true }
                            .buttonStyle(.accentProminent)
                    }
                } else if locksTab && !chats.isUnlocked {
                    locked
                } else {
                    list
                        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Search messages")
                        .onSubmit(of: .search) { Task { await submitSearch() } }
                        .overlay(alignment: .bottomTrailing) { newChatButton }
                }
            }
            .navigationTitle("Messages")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                if isSignedIn {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Message settings", systemImage: "gearshape") { showsSettings = true }
                    }
                }
            }
            .homeRouteDestinations()
        }
        .routes(into: $path)
        .task(id: "\(app.sessionID)-\(isSignedIn)") {
            guard isSignedIn else { return }
            await chats.refresh(using: app.client, everything: !chats.hasEverything)
        }
        .onAppear {
            guard isSignedIn else { return }
            Task { await chats.refreshIfStale(using: app.client) }
        }
        .sheet(isPresented: $showsSettings) { MessagesSettingsView() }
        .sheet(isPresented: $showsNewChat) {
            NewChatView { person in
                showsNewChat = false
                open(person)
            }
        }
        .alert("New folder", isPresented: .init(get: { namingFolderFor != nil }, set: { if !$0 { namingFolderFor = nil } })) {
            TextField("Name", text: $folderName)
            Button("Cancel", role: .cancel) { folderName = "" }
            Button("Add") {
                chats.addFolder(named: folderName, with: namingFolderFor ?? nil)
                folderName = ""
            }
        } message: {
            Text("Folders are kept on this phone only.")
        }
        .alert(Text(verbatim: notice ?? ""), isPresented: .init(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .onChange(of: chats.revealsHidden) { _, shown in
            if shown { filter = .hidden } else if filter == .hidden { filter = .all }
        }
    }

    // MARK: Locked

    private var locked: some View {
        ContentUnavailableView {
            Label("Messages are locked", systemImage: "lock.fill")
        } description: {
            Text("Unlock with \(PrivacyShield.method ?? String(localized: "your passcode")) to see your chats.")
        } actions: {
            Button("Unlock") { Task { await chats.unlockTab() } }
                .buttonStyle(.accentProminent)
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await chats.unlockTab() }
        }
    }

    // MARK: List

    private var list: some View {
        let all = chats.sorted(chats.conversations(me: myID))
        let shown = all.filter(matchesFilter)
        return List {
            if query.isEmpty {
                FilterChips(filter: $filter, organisation: chats.organisation, revealsHidden: chats.revealsHidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowSeparator(.hidden)
                ForEach(shown) { chat in row(chat) }
            } else {
                searchResults(all)
            }
            footer(isEmpty: shown.isEmpty && query.isEmpty)
        }
        .listStyle(.plain)
        .refreshable { await chats.refresh(using: app.client, everything: false) }
    }

    private func matchesFilter(_ chat: Conversation) -> Bool {
        let o = chats.organisation
        let hidden = o.hidden.contains(chat.id)
        switch filter {
        case .hidden: return chats.revealsHidden && hidden
        default: guard !hidden else { return false }
        }
        switch filter {
        case .all: return !o.archived.contains(chat.id)
        case .unread: return chat.hasUnread && !o.archived.contains(chat.id)
        case .starred: return o.starred.contains(chat.id)
        case let .folder(id): return o.folders.first { $0.id == id }?.members.contains(chat.id) == true
        case .archived: return o.archived.contains(chat.id)
        case .hidden: return false
        }
    }

    @ViewBuilder
    private func footer(isEmpty: Bool) -> some View {
        if chats.isSyncing && chats.items.isEmpty {
            HStack { Spacer(); ProgressView(); Spacer() }.listRowSeparator(.hidden)
        } else if let error = chats.error, chats.items.isEmpty {
            ContentUnavailableView("Couldn't load your messages", systemImage: "exclamationmark.triangle", description: Text(error))
                .listRowSeparator(.hidden)
        } else if isEmpty, chats.hasSynced || !chats.items.isEmpty {
            Group {
                if filter == .all {
                    ContentUnavailableView("No messages yet", systemImage: "paperplane",
                                           description: Text("Tap the pencil to write to someone."))
                } else {
                    ContentUnavailableView("Nothing here", systemImage: "tray")
                }
            }
            .listRowSeparator(.hidden)
        }
    }

    private func row(_ chat: Conversation) -> some View {
        let o = chats.organisation
        return Button { open(chat.person) } label: {
            HStack(spacing: 8) {
                ConversationRow(conversation: chat, myID: myID)
                VStack(spacing: 4) {
                    if o.isPinned(chat.id) { Image(systemName: "pin.fill").accessibilityLabel("Pinned") }
                    if o.starred.contains(chat.id) { Image(systemName: "star.fill").accessibilityLabel("Starred") }
                    if o.muted.contains(chat.id) { Image(systemName: "bell.slash.fill").accessibilityLabel("Muted") }
                    if o.locked.contains(chat.id) { Image(systemName: "lock.fill").accessibilityLabel("Locked") }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .leading) {
            Button(o.isPinned(chat.id) ? "Unpin" : "Pin", systemImage: o.isPinned(chat.id) ? "pin.slash" : "pin") {
                chats.change { $0.setPinned(chat.id, !$0.isPinned(chat.id)) }
            }
            .tint(.orange)
        }
        .swipeActions(edge: .trailing) {
            Button(o.archived.contains(chat.id) ? "Unarchive" : "Archive", systemImage: "archivebox") {
                chats.change { $0.archived.formSymmetricDifference([chat.id]) }
            }
            .tint(.gray)
        }
        .contextMenu { menu(for: chat) }
    }

    @ViewBuilder
    private func menu(for chat: Conversation) -> some View {
        let o = chats.organisation
        let id = chat.id
        Button(o.isPinned(id) ? "Unpin" : "Pin", systemImage: o.isPinned(id) ? "pin.slash" : "pin") {
            chats.change { $0.setPinned(id, !$0.isPinned(id)) }
        }
        Button(o.starred.contains(id) ? "Remove star" : "Star", systemImage: o.starred.contains(id) ? "star.slash" : "star") {
            chats.change { $0.starred.formSymmetricDifference([id]) }
        }
        Button(o.muted.contains(id) ? "Unmute" : "Mute", systemImage: o.muted.contains(id) ? "bell" : "bell.slash") {
            chats.change { $0.muted.formSymmetricDifference([id]) }
        }
        Menu("Folder", systemImage: "folder") {
            ForEach(o.folders) { folder in
                Button {
                    chats.change { organisation in
                        guard let index = organisation.folders.firstIndex(where: { $0.id == folder.id }) else { return }
                        organisation.folders[index].members.formSymmetricDifference([id])
                    }
                } label: {
                    if folder.members.contains(id) { Label(folder.name, systemImage: "checkmark") } else { Text(folder.name) }
                }
            }
            Button("New folder…", systemImage: "folder.badge.plus") { namingFolderFor = .some(id) }
        }
        Button(o.archived.contains(id) ? "Unarchive" : "Archive", systemImage: "archivebox") {
            chats.change { $0.archived.formSymmetricDifference([id]) }
        }
        Divider()
        Button(o.locked.contains(id) ? "Remove lock" : "Lock", systemImage: o.locked.contains(id) ? "lock.open" : "lock") {
            Task {
                // Taking a lock off needs the same check as opening.
                if o.locked.contains(id), !(await ChatsModel.authenticate(reason: String(localized: "Remove the lock from this chat"))) { return }
                chats.change { $0.locked.formSymmetricDifference([id]) }
            }
        }
        Button(o.hidden.contains(id) ? "Unhide" : "Hide", systemImage: o.hidden.contains(id) ? "eye" : "eye.slash") {
            if o.hidden.contains(id) {
                chats.change { $0.hidden.remove(id) }
                // The last hidden chat came back: the Hidden list would show nothing.
                if filter == .hidden, chats.organisation.hidden.isEmpty { filter = .all }
            } else if chats.hasSecretWord {
                chats.change { $0.hidden.insert(id) }
            } else {
                notice = String(localized: "Set a secret word in message settings first. Hidden chats show only after you search for it.")
            }
        }
    }

    // MARK: Search

    @ViewBuilder
    private func searchResults(_ all: [Conversation]) -> some View {
        let term = query.trimmingCharacters(in: .whitespaces)
        let visible = all.filter { chats.isVisible($0.id) }
        let people = visible.filter {
            $0.person.name.localizedStandardContains(term) || ($0.person.displayName?.localizedStandardContains(term) ?? false)
        }
        let hits: [(chat: Conversation, message: PrivateMessage)] = visible.flatMap { chat in
            chat.messages.compactMap { item in
                guard let message = item.message, !message.isDeleted, message.content.localizedStandardContains(term) else { return nil }
                return (chat, message)
            }
        }
        if !people.isEmpty {
            Section("Chats") {
                ForEach(people) { row($0) }
            }
        }
        if !hits.isEmpty {
            Section("Messages") {
                ForEach(hits.prefix(200), id: \.message.id) { hit in
                    Button { open(hit.chat.person) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(hit.chat.person.shownName).font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(hit.message.published.shortAge).font(.caption).foregroundStyle(.secondary)
                            }
                            Text(hit.message.content.markdownPreview)
                                .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        if people.isEmpty && hits.isEmpty {
            ContentUnavailableView.search(text: term).listRowSeparator(.hidden)
        }
        if !chats.hasEverything {
            Text("Search looks only through the messages downloaded to this phone. Older ones download when you open the tab.")
                .font(.footnote).foregroundStyle(.secondary).listRowSeparator(.hidden)
        }
    }

    /// The secret word, typed and sent, shows the hidden chats. Anything else searches.
    private func submitSearch() async {
        let word = query
        guard chats.hasSecretWord, await chats.reveal(with: word) else { return }
        query = ""
    }

    // MARK: Opening

    private var newChatButton: some View {
        Button { showsNewChat = true } label: {
            Image(systemName: "square.and.pencil")
                .font(.title2.weight(.semibold))
                .frame(width: 58, height: 58)
                .glassBackground(in: Circle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, 20)
        .padding(.bottom, 12)
        .accessibilityLabel("New message")
    }

    private func open(_ person: Person) {
        Task {
            guard await chats.mayOpen(person.id) else { return }
            path.append(.conversation(person))
        }
    }
}

/// Which chats the list shows.
enum ChatFilter: Hashable {
    case all, unread, starred, archived, hidden
    case folder(UUID)
}

/// The row of choices over the list: all, unread, starred, each folder, archived.
private struct FilterChips: View {
    @Binding var filter: ChatFilter
    let organisation: ChatOrganisation
    let revealsHidden: Bool
    @Environment(ChatsModel.self) private var chats

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if revealsHidden {
                    chip(Text("Hidden"), .hidden, systemImage: "eye.slash")
                }
                chip(Text("All"), .all)
                chip(Text("Unread"), .unread)
                chip(Text("Starred"), .starred)
                ForEach(organisation.folders) { folder in
                    chip(Text(verbatim: folder.name), .folder(folder.id))
                        .contextMenu {
                            Button("Delete folder", systemImage: "trash", role: .destructive) {
                                if filter == .folder(folder.id) { filter = .all }
                                chats.change { $0.folders.removeAll { $0.id == folder.id } }
                            }
                        }
                }
                if !organisation.archived.isEmpty {
                    chip(Text("Archived"), .archived, systemImage: "archivebox")
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func chip(_ title: Text, _ value: ChatFilter, systemImage: String? = nil) -> some View {
        let selected = filter == value
        return Button { filter = value } label: {
            HStack(spacing: 4) {
                if let systemImage { Image(systemName: systemImage) }
                title
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .foregroundStyle(selected ? Color(.systemBackground) : .primary)
            .background(selected ? Color.primary : Color(.secondarySystemBackground), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
