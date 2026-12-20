import SwiftUI
import OpenLemmyKit

@MainActor
@Observable
final class PostDetailModel {
    var post: Post
    private var collection = CommentCollection()
    private(set) var tree: [CommentNode] = []
    private(set) var isLoading = false
    private(set) var loadingReplies: Set<Int> = []
    /// Comments whose "more replies" request brought nothing new; the button is hidden for them.
    private(set) var exhausted: Set<Int> = []
    private(set) var error: String?
    var sort: CommentSort = AppPrefs.commentSort
    var collapsed: Set<Int> = []
    /// When set, only this comment's thread shows: its parent for context, the comment,
    /// and its replies. Opened from a link, search, a profile or the inbox.
    private(set) var focus: Comment?

    init(post: Post, focus: Comment? = nil) {
        self.post = post
        self.focus = focus
    }

    /// Leaves the single thread for the whole discussion.
    func showAllComments(using client: (any LemmyClient)?) async {
        focus = nil
        await load(using: client)
    }

    /// Set before loading, from the account's settings.
    var collapsesBots = false
    /// Bot comments that were collapsed once; opening one keeps it open.
    private var seenBotComments: Set<Int> = []

    private func rebuildTree() {
        if collapsesBots {
            // What you opened this thread for stays readable, with everything above it.
            let kept = Set(focus?.path ?? [])
            for comment in collection.comments where comment.creator.isBot && !kept.contains(comment.id) {
                if seenBotComments.insert(comment.id).inserted { collapsed.insert(comment.id) }
            }
        }
        tree = collection.tree
    }

    var visibleComments: [CommentNode] {
        CommentTree.flatten(tree, collapsed: collapsed)
    }

    func load(using client: (any LemmyClient)?) async {
        guard let client else { return }
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            async let fresh = client.post(id: post.id)
            if let focus {
                async let thread = client.comments(CommentQuery(postID: post.id, parentID: focus.id, sort: sort, maxDepth: 8))
                // One level up, so a reply is read with what it answers.
                async let parent: Comment? = focus.parentID == nil ? nil : (try? await client.comment(id: focus.parentID!))
                var loaded = try await thread
                if let parent = await parent { loaded.insert(parent, at: 0) }
                if !loaded.contains(where: { $0.id == focus.id }) { loaded.append(focus) }
                post = try await fresh
                collection = CommentCollection(loaded)
            } else {
                async let comments = client.comments(CommentQuery(postID: post.id, sort: sort))
                post = try await fresh
                collection = CommentCollection(try await comments)
            }
            rebuildTree()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func toggleCollapse(_ id: Int) {
        if collapsed.contains(id) { collapsed.remove(id) } else { collapsed.insert(id) }
    }

    func vote(_ tapped: Vote, using client: (any LemmyClient)?) async {
        guard let client, client.isAuthenticated else {
            error = LemmyError.notLoggedIn.localizedDescription
            return
        }
        let old = post
        let newVote = post.myVote.toggled(tapped)
        post = post.applyingVote(newVote)
        do {
            post = try await client.vote(postID: old.id, newVote)
        } catch {
            post = old
            self.error = error.localizedDescription
        }
    }

    func toggleSave(using client: (any LemmyClient)?) async {
        guard let client, client.isAuthenticated else {
            error = LemmyError.notLoggedIn.localizedDescription
            return
        }
        let old = post
        post.isSaved.toggle()
        do {
            post = try await client.save(postID: old.id, post.isSaved)
        } catch {
            post = old
            self.error = error.localizedDescription
        }
    }

    func vote(comment: Comment, _ tapped: Vote, using client: (any LemmyClient)?) async {
        guard let client, client.isAuthenticated else {
            error = LemmyError.notLoggedIn.localizedDescription
            return
        }
        let newVote = comment.myVote.toggled(tapped)
        update(comment.applyingVote(newVote))
        do {
            update(try await client.vote(commentID: comment.id, newVote))
        } catch {
            update(comment)
            self.error = error.localizedDescription
        }
    }

    func toggleSave(comment: Comment, using client: (any LemmyClient)?) async {
        guard let client, client.isAuthenticated else {
            error = LemmyError.notLoggedIn.localizedDescription
            return
        }
        var optimistic = comment
        optimistic.isSaved.toggle()
        update(optimistic)
        do {
            update(try await client.save(commentID: comment.id, optimistic.isSaved))
        } catch {
            update(comment)
            self.error = error.localizedDescription
        }
    }

    /// Fetches the replies the first request left out (Lemmy caps it at 300 comments).
    func loadReplies(to comment: Comment, using client: (any LemmyClient)?) async {
        guard let client, !loadingReplies.contains(comment.id) else { return }
        loadingReplies.insert(comment.id)
        defer { loadingReplies.remove(comment.id) }
        do {
            let replies = try await client.comments(
                CommentQuery(postID: comment.postID, parentID: comment.id, sort: sort, maxDepth: 6, limit: 50)
            )
            let before = collection.comments.count
            collection.merge(replies)
            if collection.comments.count == before { exhausted.insert(comment.id) }
            collapsed.remove(comment.id)
            rebuildTree()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func update(_ comment: Comment) {
        collection.replace(comment)
        rebuildTree()
    }

    func apply(_ ban: CommunityBan) {
        guard post.community.id == ban.communityID else { return }
        if post.creator.id == ban.personID { post.creator.isBannedFromCommunity = ban.isBanned }
        for var comment in collection.comments where comment.creator.id == ban.personID {
            comment.creator.isBannedFromCommunity = ban.isBanned
            collection.replace(comment)
        }
        rebuildTree()
    }

    /// Locking a comment locks every reply under it too, on the instance and here.
    func lock(_ comment: Comment, using client: (any LemmyClient)?) async {
        guard let client else { return }
        do {
            let locked = try await client.lock(commentID: comment.id, !comment.isLocked, reason: "")
            for var reply in collection.comments where reply.path.contains(comment.id) && reply.id != comment.id {
                reply.isLocked = locked.isLocked
                collection.replace(reply)
            }
            update(locked)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func distinguish(_ comment: Comment, using client: (any LemmyClient)?) async {
        guard let client else { return }
        do {
            update(try await client.distinguish(commentID: comment.id, !comment.isDistinguished))
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Shows a comment the user just posted, with its parent thread expanded.
    func add(_ comment: Comment) {
        collection.insertNew(comment)
        seenBotComments.insert(comment.id)
        comment.path.dropLast().forEach { collapsed.remove($0) }
        post.commentCount += 1
        rebuildTree()
    }

    /// Comments being deleted (erasing takes two requests, so it can take a moment).
    private(set) var deleting: Set<Int> = []
    private(set) var isDeletingPost = false

    func delete(_ comment: Comment, erase: Bool, accountID: String?, using client: (any LemmyClient)?) async {
        guard let client, client.isAuthenticated else { return }
        deleting.insert(comment.id)
        defer { deleting.remove(comment.id) }
        do {
            if erase {
                update(try await client.eraseComment(comment))
                ErasedComments.insert(comment.id, for: accountID)
            } else {
                update(try await client.deleteComment(id: comment.id, true))
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Returns true when the post was deleted.
    func deletePost(erase: Bool, using client: (any LemmyClient)?) async -> Bool {
        guard let client, client.isAuthenticated else { return false }
        isDeletingPost = true
        defer { isDeletingPost = false }
        do {
            post = erase ? try await client.erasePost(post) : try await client.deletePost(id: post.id, true)
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func clearError() { error = nil }
}

struct PostDetailView: View {
    let onChange: (Post) -> Void

    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @Environment(\.dismiss) private var dismiss
    @State private var model: PostDetailModel
    @State private var composer: CommentComposerTarget?
    @State private var editingPost: Post?
    @State private var isConfirmingPostDelete = false
    @AppStorage(DeleteChoices.alwaysEraseKey) private var alwaysErase = false

    init(post: Post, focus: Comment? = nil, onChange: @escaping (Post) -> Void) {
        self.onChange = onChange
        _model = State(initialValue: PostDetailModel(post: post, focus: focus))
    }

    private func load() async {
        model.collapsesBots = app.display.collapseBotComments
        await model.load(using: app.client)
    }

    var body: some View {
        ScrollViewReader { proxy in
            detailList
                // A single thread sits below the post: bring it into view once it loads.
                .onChange(of: model.isLoading) { wasLoading, isLoading in
                    guard wasLoading, !isLoading, let focus = model.focus else { return }
                    withAnimation { proxy.scrollTo("focus-\(focus.id)", anchor: .top) }
                }
        }
    }

    private var detailList: some View {
        List {
            PostCard(
                post: model.post,
                blurNSFW: app.nsfw.blurs(model.post, in: .chosen),
                showsBody: true,
                onVote: { vote in if app.requireSignIn() { Task { await model.vote(vote, using: app.client) } } },
                onSave: { if app.requireSignIn() { Task { await model.toggleSave(using: app.client) } } }
            )
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)

            if let focus = model.focus {
                Button {
                    Task { await model.showAllComments(using: app.client) }
                } label: {
                    HStack {
                        Label("One thread from this post", systemImage: "text.bubble")
                            .foregroundStyle(Color.secondary)
                        Spacer()
                        Text("Show all \(model.post.commentCount.compact)")
                            .fontWeight(.semibold)
                    }
                    .font(.subheadline)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                .listRowSeparator(.hidden)
                .accessibilityHint("Shows every comment on the post")
                .id("focus-\(focus.id)")
            }

            if model.isLoading && model.tree.isEmpty {
                HStack { Spacer(); ProgressView(); Spacer() }
                    .listRowSeparator(.hidden)
                    .padding()
            } else if model.tree.isEmpty && model.error == nil {
                Text("No comments yet.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .listRowSeparator(.hidden)
            }

            ForEach(model.visibleComments) { node in
                CommentRow(
                    node: node,
                    isCollapsed: model.collapsed.contains(node.id),
                    isLoadingReplies: model.loadingReplies.contains(node.id),
                    canLoadReplies: !model.exhausted.contains(node.id),
                    isMine: isMine(node.comment.creator),
                    canReply: !model.post.isLocked,
                    moderates: app.canModerate(model.post.community) ? model.post.community : nil,
                    isDeleting: model.deleting.contains(node.id),
                    onReply: { if app.requireSignIn() { composer = .replyToComment(node.comment) } },
                    onEdit: { composer = .edit(node.comment) },
                    onDelete: { erase in
                        Task { await model.delete(node.comment, erase: erase, accountID: app.activeAccount?.id, using: app.client) }
                    },
                    onVote: { vote in
                        if app.requireSignIn() {
                            Task { await model.vote(comment: node.comment, vote, using: app.client) }
                        }
                    },
                    onDistinguish: { Task { await model.distinguish(node.comment, using: app.client) } },
                    onLock: { Task { await model.lock(node.comment, using: app.client) } },
                    onLoadReplies: { Task { await model.loadReplies(to: node.comment, using: app.client) } }
                )
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(.snappy) { model.toggleCollapse(node.id) } }
                .commentSwipeActions(
                    node.comment,
                    canReply: !model.post.isLocked && !node.comment.isLocked,
                    onVote: { vote in
                        if app.requireSignIn() { Task { await model.vote(comment: node.comment, vote, using: app.client) } }
                    },
                    onReply: { if app.requireSignIn() { composer = .replyToComment(node.comment) } },
                    onSave: {
                        if app.requireSignIn() { Task { await model.toggleSave(comment: node.comment, using: app.client) } }
                    }
                )
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                .listRowBackground(model.focus?.id == node.id ? Color.accentColor.opacity(0.08) : nil)
            }
        }
        .listStyle(.plain)
        .rowSheets()
        .disabled(model.isDeletingPost)
        .overlay {
            if model.isDeletingPost {
                WorkingBadge("Deleting…")
            }
        }
        .safeAreaInset(edge: .bottom) { commentBar }
        .sheet(item: $composer) { target in
            CommentComposer(target: target) { saved in
                if case .edit = target { model.update(saved) } else { model.add(saved) }
            }
        }
        .sheet(item: $editingPost) { post in
            PostComposer(editing: post) { saved in model.post = saved }
        }
        .navigationTitle("c/\(model.post.community.name)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isMine(model.post.creator) && !model.post.isDeleted {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Edit post", systemImage: "pencil") { editingPost = model.post }
                        Button("Delete post", systemImage: "trash", role: .destructive) { isConfirmingPostDelete = true }
                    } label: {
                        if model.isDeletingPost {
                            ProgressView()
                        } else {
                            Label("More", systemImage: "ellipsis")
                        }
                    }
                    .disabled(model.isDeletingPost)
                    // Asked from the button, so on iOS 26 the question opens beside it.
                    .confirmationDialog("Delete this post?", isPresented: $isConfirmingPostDelete, titleVisibility: .visible) {
                        DeleteChoices.buttons(alwaysErase: alwaysErase) { erase in
                            Task { if await model.deletePost(erase: erase, using: app.client) { dismiss() } }
                        }
                    } message: {
                        DeleteChoices.message(alwaysErase: alwaysErase)
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Sort comments", selection: $model.sort) {
                        ForEach(CommentSort.allCases, id: \.self) { sort in
                            Text(sort.title).tag(sort)
                        }
                    }
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                }
            }
        }
        .refreshable { await load() }
        .task(id: model.sort) { await load() }
        .onChange(of: model.post) { _, post in onChange(post) }
        // Changes made from the post's "…" menu (hide, mark read) arrive through Home.
        .onChange(of: home.updatedPost) { _, post in
            if let post, post.id == model.post.id, post != model.post { model.post = post }
        }
        .onChange(of: home.updatedComment) { _, comment in if let comment { model.update(comment) } }
        .onChange(of: home.updatedBan) { _, ban in if let ban { model.apply(ban) } }
        .alert(
            "Something went wrong",
            isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.clearError() } }),
            actions: { Button("OK") { model.clearError() } },
            message: { Text(model.error ?? "") }
        )
    }

    private func isMine(_ person: Person) -> Bool {
        app.isMe(person)
    }

    @ViewBuilder
    private var commentBar: some View {
        Group {
            if model.post.isLocked {
                Label("Comments are locked", systemImage: "lock.fill")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            } else {
                Button {
                    if app.requireSignIn() { composer = .replyToPost(model.post) }
                } label: {
                    HStack {
                        Text("Add a comment")
                        Spacer()
                        Image(systemName: "square.and.pencil")
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color(.secondarySystemBackground), in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
        .background(.bar)
    }
}

struct CommentRow: View {
    @Environment(\.openRoute) private var openRoute
    @Environment(AppModel.self) private var app
    @Environment(\.presentRowSheet) private var presentRowSheet
    let node: CommentNode
    let isCollapsed: Bool
    let isLoadingReplies: Bool
    let canLoadReplies: Bool
    let isMine: Bool
    let canReply: Bool
    /// The community, when you moderate it.
    var moderates: Community? = nil
    /// True while the delete (or erase) request is on its way.
    var isDeleting = false
    let onReply: () -> Void
    let onEdit: () -> Void
    /// Called once the person confirms, with whether to erase the text too.
    let onDelete: (_ erase: Bool) -> Void
    let onVote: (Vote) -> Void
    /// Marks or unmarks your own comment as written as a moderator.
    var onDistinguish: () -> Void = {}
    /// Locks or unlocks the replies under the comment (Lemmy 1.0 and later).
    var onLock: () -> Void = {}
    let onLoadReplies: () -> Void

    // The row asks, not the list: on iOS 26 the question opens beside the view that asks.
    @State private var isConfirmingDelete = false
    @AppStorage(DeleteChoices.alwaysEraseKey) private var alwaysErase = false
    @State private var reporting: ReportTarget?
    @State private var blocking: BlockTarget?
    @State private var error: String?

    private var comment: Comment { node.comment }

    /// Moderators can still answer under a locked comment.
    private var offersReply: Bool {
        canReply && !comment.isDeleted && !comment.isRemoved && (!comment.isLocked || moderates != nil)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(0..<comment.depth, id: \.self) { level in
                Rectangle()
                    .fill(Color.threadColor(level))
                    .frame(width: 2)
                    .padding(.leading, level == 0 ? 12 : 10)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Button { openRoute(.person(comment.creator)) } label: {
                        Text(comment.creator.shownName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(comment.isDistinguished ? .green : .primary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityHint("Opens the profile")
                    if comment.creator.isModerator {
                        Image(systemName: "shield.fill").font(.caption2).foregroundStyle(.green)
                    }
                    if comment.creator.isAdmin {
                        Image(systemName: "checkmark.seal.fill").font(.caption2).foregroundStyle(.red)
                    }
                    if comment.creator.isBot {
                        Image(systemName: "cpu").font(.caption2).foregroundStyle(.secondary)
                            .accessibilityLabel("Bot")
                    }
                    NoteMark(person: comment.creator).font(.caption2)
                    if comment.isLocked {
                        Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.orange)
                            .accessibilityLabel("Replies locked")
                    }
                    Text("· \(comment.published.shortAge)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if isCollapsed {
                        Group {
                            if node.descendantCount > 0 {
                                Text("+\(node.descendantCount)")
                            } else {
                                Image(systemName: "chevron.down").accessibilityLabel("Collapsed")
                            }
                        }
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    }
                    if app.showsScores {
                        Text(comment.score.compact)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(comment.myVote == .up ? Color.upvote : comment.myVote == .down ? Color.downvote : .secondary)
                    }
                }

                if !isCollapsed {
                    Group {
                        if comment.isRemoved {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Removed by a moderator").italic()
                                // The instance still sends the text to moderators.
                                if moderates != nil, !comment.content.isEmpty {
                                    MarkdownView(comment.content, font: .subheadline)
                                }
                            }
                        } else if comment.isDeleted {
                            Text("Deleted by its author").italic()
                        } else if app.isHidden(comment.creator) {
                            Text("From someone you blocked").italic()
                        } else {
                            MarkdownView(comment.content, font: .subheadline)
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(comment.isRemoved || comment.isDeleted || app.isHidden(comment.creator) ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 18) {
                        Button { onVote(.up) } label: {
                            Image(systemName: comment.myVote == .up ? "arrowshape.up.fill" : "arrowshape.up")
                                .foregroundStyle(comment.myVote == .up ? Color.upvote : .secondary)
                        }
                        .accessibilityLabel("Upvote")
                        Button { onVote(.down) } label: {
                            Image(systemName: comment.myVote == .down ? "arrowshape.down.fill" : "arrowshape.down")
                                .foregroundStyle(comment.myVote == .down ? Color.downvote : .secondary)
                        }
                        .accessibilityLabel("Downvote")
                        if offersReply {
                            Button(action: onReply) {
                                Image(systemName: "arrowshape.turn.up.left")
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityLabel("Reply")
                        }
                        if isDeleting {
                            HStack(spacing: 4) {
                                ProgressView().controlSize(.mini)
                                Text("Deleting…")
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        if canLoadReplies, node.ownHiddenReplyCount > 0 {
                            Button(action: onLoadReplies) {
                                HStack(spacing: 4) {
                                    if isLoadingReplies { ProgressView().controlSize(.mini) }
                                    Text("\(node.ownHiddenReplyCount) more replies")
                                }
                                .font(.caption.weight(.medium))
                            }
                            .disabled(isLoadingReplies)
                        }
                    }
                    .font(.footnote)
                    .buttonStyle(.borderless)
                }
            }
            .contextMenu {
                if offersReply {
                    Button("Reply", systemImage: "arrowshape.turn.up.left", action: onReply)
                }
                if !comment.isDeleted && !comment.isRemoved {
                    Button("Copy text", systemImage: "doc.on.doc") { UIPasteboard.general.string = comment.content }
                }
                if let link = comment.apID {
                    ShareLink(item: link) { Label("Share", systemImage: "square.and.arrow.up") }
                }
                if isMine && !comment.isDeleted && !isDeleting {
                    Divider()
                    Button("Edit", systemImage: "pencil", action: onEdit)
                    Button("Delete", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
                }
                if let moderates, let presentRowSheet {
                    Divider()
                    if isMine && !comment.isDeleted && !comment.isRemoved {
                        Button(comment.isDistinguished ? "Unmark as moderator" : "Mark as moderator",
                               systemImage: comment.isDistinguished ? "shield.slash" : "shield", action: onDistinguish)
                    }
                    Button("See votes", systemImage: "arrow.up.arrow.down") { presentRowSheet(.votes(.comment(comment))) }
                    if app.client?.hasLemmy1Moderation == true, !comment.isDeleted, !comment.isRemoved {
                        Button(comment.isLocked ? "Unlock replies" : "Lock replies",
                               systemImage: comment.isLocked ? "lock.open" : "lock", action: onLock)
                        if !isMine {
                            Button("Warn author…", systemImage: "exclamationmark.bubble") {
                                presentRowSheet(.warn(.comment(comment)))
                            }
                        }
                    }
                    // Your own comments you delete instead.
                    if !comment.isDeleted, !isMine || comment.isRemoved {
                        Button(comment.isRemoved ? "Restore…" : "Remove…",
                               systemImage: comment.isRemoved ? "arrow.uturn.backward" : "xmark.bin",
                               role: comment.isRemoved ? nil : .destructive) { presentRowSheet(.remove(.comment(comment))) }
                    }
                    if !isMine {
                        BanButton(person: comment.creator, community: moderates) { presentRowSheet(.ban($0)) }
                    }
                    if app.isAdmin {
                        if !isMine {
                            Button("Ban from instance…", systemImage: "person.fill.xmark", role: .destructive) {
                                presentRowSheet(.instanceBan(InstanceBanTarget(person: comment.creator)))
                            }
                        }
                        Button("Purge comment…", systemImage: "trash.slash", role: .destructive) {
                            presentRowSheet(.purgeComment(comment))
                        }
                    }
                }
                if !isMine && !comment.isDeleted && !comment.isRemoved {
                    Divider()
                    Button("Report", systemImage: "flag", role: .destructive) {
                        if app.requireSignIn() {
                            if let presentRowSheet { presentRowSheet(.report(.comment(comment))) } else { reporting = .comment(comment) }
                        }
                    }
                    if !app.isBlocked(comment.creator) {
                        Button("Block u/\(comment.creator.name)", systemImage: "person.slash", role: .destructive) {
                            if app.requireSignIn() { blocking = .person(comment.creator) }
                        }
                    }
                }
            }
            .sheet(item: $reporting) { ReportSheet(target: $0) }
            .blockConfirmation($blocking, app: app) { error = $0 }
            .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: {
                Text(error ?? "")
            }
            .confirmationDialog("Delete this comment?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                DeleteChoices.buttons(alwaysErase: alwaysErase) { onDelete($0) }
            } message: {
                DeleteChoices.message(alwaysErase: alwaysErase)
            }
            .padding(.leading, 12)
            .padding(.trailing, 16)
            .padding(.vertical, 10)
        }
    }
}

extension Color {
    static func threadColor(_ level: Int) -> Color {
        let palette: [Color] = [.blue, .teal, .green, .yellow, .orange, .pink, .purple]
        return palette[level % palette.count].opacity(0.7)
    }
}

extension CommentSort {
    var title: String {
        switch self {
        case .hot: String(localized: "Hot")
        case .top: String(localized: "Top")
        case .new: String(localized: "New")
        case .old: String(localized: "Old")
        case .controversial: String(localized: "Controversial")
        }
    }
}
