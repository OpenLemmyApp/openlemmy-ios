import SwiftUI
import OpenLemmyKit

/// Replies, mentions, private messages and other notifications.
struct InboxView: View {
    @Environment(AppModel.self) private var app
    @State private var model = InboxModel()
    @State private var path: [HomeRoute] = []
    @State private var replying: CommentComposerTarget?
    @State private var reporting: ReportTarget?
    @State private var blocking: BlockTarget?
    @State private var error: String?

    private var isSignedIn: Bool { app.client?.isAuthenticated == true }
    private var myID: Int { app.me?.person.id ?? -1 }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if isSignedIn {
                    list
                } else {
                    ContentUnavailableView {
                        Label("Your inbox", systemImage: "tray")
                    } description: {
                        Text("Sign in to see replies, mentions and messages.")
                    } actions: {
                        Button("Sign in") { app.isSignInSheetShown = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle("Inbox")
            .toolbar { if isSignedIn { toolbar } }
            .homeRouteDestinations()
        }
        .routes(into: $path)
        .environment(model)
        .task(id: "\(app.sessionID)-\(isSignedIn)-\(model.filter)-\(model.unreadOnly)") {
            guard isSignedIn else { return }
            await model.reload(using: app.client)
            // What the list shows and the tab badge should agree.
            await app.refreshUnread()
        }
        .sheet(item: $replying) { target in
            CommentComposer(target: target) { _ in }
        }
        .sheet(item: $reporting) { ReportSheet(target: $0) }
        .blockConfirmation($blocking, app: app) { error = $0 }
        .alert("Something went wrong", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    // MARK: List

    private var list: some View {
        @Bindable var model = model
        return List {
            Picker("Show", selection: $model.filter) {
                Text("All").tag(InboxFilter.all)
                Text("Replies").tag(InboxFilter.replies)
                Text("Mentions").tag(InboxFilter.mentions)
                Text("Messages").tag(InboxFilter.messages)
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)

            if model.filter == .messages {
                ForEach(Conversation.group(model.items, me: myID)) { conversation in
                    // A button rather than a link, so the list can show the chat as read
                    // as it opens (the chat marks it read on the server).
                    Button {
                        model.noteConversationOpened(with: conversation.person.id)
                        path.append(.conversation(conversation.person))
                    } label: {
                        HStack(spacing: 8) {
                            ConversationRow(conversation: conversation, myID: myID)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .task { await loadMore(after: conversation.messages.last) }
                }
            } else {
                ForEach(model.items) { item in
                    row(item)
                        .task { await model.loadMoreIfNeeded(current: item, using: app.client) }
                }
            }

            footer
        }
        .listStyle(.plain)
        .refreshable {
            await model.reload(using: app.client)
            await app.refreshUnread()
        }
    }

    @ViewBuilder
    private var footer: some View {
        if model.isLoading {
            HStack { Spacer(); ProgressView(); Spacer() }
                .listRowSeparator(.hidden)
        } else if let error = model.error {
            ContentUnavailableView("Couldn't load your inbox", systemImage: "exclamationmark.triangle", description: Text(error))
                .listRowSeparator(.hidden)
        } else if model.hasLoaded, model.items.isEmpty {
            emptyState.listRowSeparator(.hidden)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.unreadOnly {
            ContentUnavailableView("All caught up", systemImage: "checkmark.circle", description: Text("Nothing unread here."))
        } else {
            switch model.filter {
            case .all: ContentUnavailableView("Nothing here yet", systemImage: "tray", description: Text("Replies to your posts and comments, mentions and messages show up here."))
            case .replies: ContentUnavailableView("No replies yet", systemImage: "arrowshape.turn.up.left")
            case .mentions: ContentUnavailableView("No mentions yet", systemImage: "at")
            case .messages: ContentUnavailableView("No messages yet", systemImage: "envelope", description: Text("Open someone's profile to send them a message."))
            }
        }
    }

    // MARK: Rows

    private func row(_ item: InboxItem) -> some View {
        Button {
            open(item)
        } label: {
            InboxRow(item: item, myID: myID)
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .leading) {
            Button(item.isRead ? "Unread" : "Read", systemImage: item.isRead ? "envelope.badge" : "envelope.open") {
                setRead(item, !item.isRead)
            }
            .tint(.blue)
        }
        .swipeActions(edge: .trailing) {
            if case let .comment(comment) = item.content {
                Button("Reply", systemImage: "arrowshape.turn.up.left") { replying = .replyToComment(comment) }
                    .tint(.accentColor)
            }
        }
        .contextMenu { menu(for: item) }
    }

    @ViewBuilder
    private func menu(for item: InboxItem) -> some View {
        if case let .comment(comment) = item.content {
            Button("Reply", systemImage: "arrowshape.turn.up.left") { replying = .replyToComment(comment) }
        }
        Button(item.isRead ? "Mark as unread" : "Mark as read", systemImage: item.isRead ? "envelope.badge" : "envelope.open") {
            setRead(item, !item.isRead)
        }
        if let creator = item.creator, !app.isMe(creator) {
            Divider()
            if let target = item.reportTarget {
                Button("Report", systemImage: "flag", role: .destructive) { reporting = target }
            }
            if !app.isBlocked(creator) {
                Button("Block u/\(creator.name)", systemImage: "person.slash", role: .destructive) { blocking = .person(creator) }
            }
        }
    }

    // MARK: Actions

    private func open(_ item: InboxItem) {
        if !item.isRead, item.message == nil { setRead(item, true) }
        switch item.content {
        case let .comment(comment): path.append(.commentThread(comment))
        case let .post(post): path.append(.post(post))
        case let .message(message):
            let person = message.otherPerson(me: myID)
            // The chat marks the messages read on the server; show it here too.
            model.noteConversationOpened(with: person.id)
            path.append(.conversation(person))
        case let .modAction(action): if let id = action.postID { path.append(.postID(id)) }
        }
    }

    private func setRead(_ item: InboxItem, _ read: Bool) {
        Task {
            do {
                let change = try await model.setRead([item.id], read, using: app.client)
                if change > 0 { app.noteRead(change) } else if change < 0 { await app.refreshUnread() }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func markAllRead() {
        Task {
            do {
                try await model.markAllRead(using: app.client)
                app.noteAllRead()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func loadMore(after item: InboxItem?) async {
        guard let item else { return }
        await model.loadMoreIfNeeded(current: item, using: app.client)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        @Bindable var model = model
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Toggle("Unread only", systemImage: "envelope.badge", isOn: $model.unreadOnly)
                Button("Mark all as read", systemImage: "checkmark.circle") { markAllRead() }
                    .disabled(app.unread.total == 0 && !model.items.contains { !$0.isRead })
            } label: {
                Label("Options", systemImage: model.unreadOnly ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
            }
        }
    }
}

// MARK: - Item helpers

extension InboxItem {
    /// Whoever caused this item, when there is one person to point at.
    var creator: Person? {
        switch content {
        case let .comment(comment): comment.creator
        case let .post(post): post.creator
        case let .message(message): message.creator
        case .modAction: nil
        }
    }

    var reportTarget: ReportTarget? {
        switch content {
        case let .comment(comment): .comment(comment)
        case let .post(post): .post(post)
        case let .message(message): .message(message)
        case .modAction: nil
        }
    }
}

// MARK: - Rows

/// One reply, mention, notification or message in the inbox list.
struct InboxRow: View {
    let item: InboxItem
    let myID: Int

    private var isUnread: Bool {
        // Your own sent messages never count as unread.
        !item.isRead && item.message?.creator.id != myID
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            icon
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    headline
                        .font(.subheadline)
                        .fontWeight(isUnread ? .semibold : .regular)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Text(item.published.shortAge)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let context { context.font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                bodyText
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .overlay(alignment: .topLeading) {
            if isUnread {
                Circle().fill(Color.accentColor).frame(width: 9, height: 9)
                    .offset(x: -14, y: 14)
                    .accessibilityLabel("Unread")
            }
        }
    }

    private var icon: some View {
        let (symbol, color): (String, Color) = switch item.kind {
        case .reply: ("arrowshape.turn.up.left.fill", .blue)
        case .mention: ("at", .orange)
        case .message: ("envelope.fill", .green)
        case .subscribed: ("bell.fill", .purple)
        case .modAction: ("shield.lefthalf.filled", .red)
        }
        return ZStack(alignment: .bottomTrailing) {
            if let creator = item.creator {
                AvatarView(url: creator.avatarURL, name: creator.name, size: 36)
            } else {
                Circle().fill(color.opacity(0.15)).frame(width: 36, height: 36)
            }
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(color, in: Circle())
                .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 2))
                .offset(x: 4, y: 4)
        }
        .accessibilityHidden(true)
    }

    private var headline: Text {
        let name = Text(item.creator.map { $0.displayName ?? $0.name } ?? "").bold()
        switch item.content {
        case let .modAction(action):
            return Text(action.summary)
        case .message(let message) where message.creator.id == myID:
            return Text("You to \(message.recipient.displayName ?? message.recipient.name)")
        default:
            switch item.kind {
            case .reply: return Text("\(name) replied to you")
            case .mention: return Text("\(name) mentioned you")
            case .message: return Text("\(name) sent you a message")
            case .subscribed:
                if case .post = item.content { return Text("\(name) posted") }
                return Text("\(name) commented")
            case .modAction: return Text("A moderator acted on your content")
            }
        }
    }

    private var context: Text? {
        switch item.content {
        case let .comment(comment):
            guard let context = comment.context else { return nil }
            if let community = context.community {
                return Text("c/\(community.name) · \(context.postTitle)")
            }
            return Text(context.postTitle)
        case let .post(post):
            return Text("c/\(post.community.name)")
        case let .modAction(action):
            return action.communityName.map { Text("c/\($0)") }
        case .message:
            return nil
        }
    }

    @ViewBuilder
    private var bodyText: some View {
        switch item.content {
        case let .comment(comment):
            if comment.isRemoved {
                Text("Removed by a moderator").italic().foregroundStyle(.secondary)
            } else if comment.isDeleted {
                Text("Deleted").italic().foregroundStyle(.secondary)
            } else {
                MarkdownView(comment.content, font: .subheadline).lineLimit(4)
            }
        case let .post(post):
            Text(post.title).font(.subheadline).lineLimit(3)
        case let .message(message):
            if message.isDeleted {
                Text("Message deleted").italic().foregroundStyle(.secondary)
            } else {
                Text(message.content.markdownPreview).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
            }
        case let .modAction(action):
            if let reason = action.reason {
                Text("Reason: \(reason)").font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
            }
        }
    }
}

/// A chat with one person in the Messages list.
struct ConversationRow: View {
    let conversation: Conversation
    let myID: Int

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(url: conversation.person.avatarURL, name: conversation.person.name, size: 44)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(conversation.person.displayName ?? conversation.person.name)
                        .fontWeight(conversation.hasUnread ? .semibold : .regular)
                        .lineLimit(1)
                    Spacer()
                    if let latest = conversation.latest {
                        Text(latest.published.shortAge).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let message = conversation.latest?.message {
                    Group {
                        if message.isDeleted {
                            Text("Message deleted").italic()
                        } else if message.creator.id == myID {
                            Text("You: \(message.content.markdownPreview)")
                        } else {
                            Text(message.content.markdownPreview)
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(conversation.hasUnread ? .primary : .secondary)
                    .lineLimit(2)
                }
            }
            if conversation.hasUnread {
                Circle().fill(Color.accentColor).frame(width: 9, height: 9).accessibilityLabel("Unread")
            }
        }
        .padding(.vertical, 2)
    }
}

extension ModAction {
    /// One line for the inbox, in the person's terms rather than the server's.
    var summary: LocalizedStringKey {
        if isRevert {
            switch kind {
            case "mod_remove_comment": return "A moderator restored your comment"
            case "mod_remove_post": return "A moderator restored your post"
            case "mod_lock_post": return "A moderator unlocked your post"
            case "mod_lock_comment": return "A moderator unlocked your comment"
            case "mod_ban_from_community": return "You were unbanned from a community"
            case "admin_ban": return "An admin lifted your ban"
            default: return "A moderator undid an action on your content"
            }
        }
        switch kind {
        case "mod_remove_comment": return "A moderator removed your comment"
        case "mod_remove_post": return "A moderator removed your post"
        case "mod_lock_post": return "A moderator locked your post"
        case "mod_lock_comment": return "A moderator locked your comment"
        case "mod_warn_post": return "A moderator warned you about your post"
        case "mod_warn_comment": return "A moderator warned you about your comment"
        case "mod_ban_from_community": return "You were banned from a community"
        case "admin_ban": return "An admin banned you"
        case "mod_add_to_community": return "You were made a moderator"
        case "mod_transfer_community": return "A community was transferred to you"
        case "mod_feature_post_community", "admin_feature_post_site": return "Your post was pinned"
        case "admin_remove_community": return "An admin removed a community you moderate"
        default: return "A moderator acted on your content"
        }
    }
}
