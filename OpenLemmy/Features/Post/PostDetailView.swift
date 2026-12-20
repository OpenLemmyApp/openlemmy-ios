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

    /// Reads the post again: fresh counts, and the instance marks it read.
    func refreshPost(using client: (any LemmyClient)?) async {
        guard let client else { return }
        if let fresh = try? await client.post(id: post.id) { post = fresh }
    }

    func clearError() { error = nil }
}

/// A post on a page of its own. Opened from a list, swiping up moves on to the list's next
/// post and swiping down goes back. Opened from a link or the inbox, it is that post alone.
/// The comments open over it, from the comment button.
struct PostDetailView: View {
    let onChange: (Post) -> Void
    private let start: Post
    private let focus: Comment?
    private let feed: FeedModel?

    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @Environment(\.dismiss) private var dismiss
    @State private var currentID: Int?
    /// The latest copy of posts changed while paging, such as by a vote or a delete.
    @State private var changed: [Int: Post] = [:]
    @State private var reading: Post?
    @State private var insets = EdgeInsets()

    init(post: Post, focus: Comment? = nil, feed: FeedModel? = nil, onChange: @escaping (Post) -> Void) {
        start = post
        self.focus = focus
        self.feed = feed
        self.onChange = onChange
        _currentID = State(initialValue: post.id)
    }

    private var pages: [Post] {
        var list = [start]
        if let feed, feed.posts.contains(where: { $0.id == start.id }) {
            list = feed.posts.filter { $0.id == start.id || !app.isHidden($0) }
        }
        return list.compactMap { post in
            let latest = changed[post.id] ?? post
            return latest.isDeleted ? nil : latest
        }
    }

    private var current: Post? { pages.first { $0.id == currentID } ?? pages.first }

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(pages) { post in
                    PostPage(
                        post: post,
                        focus: post.id == start.id ? focus : nil,
                        place: feed?.place ?? .chosen,
                        isCurrent: post.id == currentID,
                        onChange: onChange,
                        onReadMore: { reading = $0 }
                    )
                    // Pages run under the top bar and the home indicator, so each one is
                    // exactly a swipe tall and none shows behind the bars; what is on
                    // them stays clear of the bars.
                    .padding(.top, insets.top)
                    .padding(.bottom, insets.bottom)
                    .containerRelativeFrame(.vertical)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $currentID)
        .scrollIndicators(.hidden)
        .ignoresSafeArea(.container, edges: .vertical)
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { insets = proxy.safeAreaInsets }
                    .onChange(of: proxy.safeAreaInsets) { _, new in insets = new }
            }
        }
        .toolbarVisibility(.hidden, for: .tabBar)
        .navigationTitle(current.map { "c/\($0.community.name)" } ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let current {
                ToolbarItem(placement: .principal) {
                    CommunityTitle(community: current.community)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    PostMenu(post: current, inTopBar: true)
                }
            }
        }
        .navigationDestination(item: $reading) { PostTextView(post: $0) }
        .onChange(of: currentID) { _, id in
            guard let feed, let post = pages.first(where: { $0.id == id }) else { return }
            Task { await feed.loadMoreIfNeeded(current: post, using: app.client) }
        }
        .onChange(of: home.updatedPost) { _, post in
            guard let post, pages.contains(where: { $0.id == post.id }) else { return }
            changed[post.id] = post
            // The last post left was deleted: nothing to show.
            if pages.isEmpty { dismiss() }
        }
    }
}

/// One post filling the screen: its media edge to edge, its text cut to fit.
private struct PostPage: View {
    let place: FeedPlace
    let isCurrent: Bool
    let onChange: (Post) -> Void
    let onReadMore: (Post) -> Void

    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @State private var model: PostDetailModel
    @State private var showsComments = false
    @State private var refreshed = false
    @State private var pageHeight: CGFloat = 0

    init(post: Post, focus: Comment?, place: FeedPlace, isCurrent: Bool,
         onChange: @escaping (Post) -> Void, onReadMore: @escaping (Post) -> Void) {
        self.place = place
        self.isCurrent = isCurrent
        self.onChange = onChange
        self.onReadMore = onReadMore
        _model = State(initialValue: PostDetailModel(post: post, focus: focus))
    }

    private var bodyText: String? {
        guard let body = model.post.body?.trimmingCharacters(in: .whitespacesAndNewlines), !body.isEmpty else { return nil }
        return body
    }

    /// A picture or a video fills the page; links and text read from the top.
    private var isVisual: Bool {
        switch model.post.media {
        case .image, .video: true
        default: false
        }
    }

    var body: some View {
        Group {
            if isVisual { visualLayout } else { readingLayout }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        .clipped()
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { pageHeight = $0 }
        .sheet(isPresented: $showsComments) {
            CommentsSheet(model: model)
        }
        .task(id: isCurrent) {
            guard isCurrent, !refreshed else { return }
            refreshed = true
            // A link to one comment opens its thread at once.
            if model.focus != nil { showsComments = true }
            // Reading the post fresh also marks it read on the instance.
            await model.refreshPost(using: app.client)
        }
        .onChange(of: model.post) { _, post in onChange(post) }
        // Changes made from the "…" menu (hide, mark read) arrive through Home.
        .onChange(of: home.updatedPost) { _, post in
            if let post, post.id == model.post.id, post != model.post { model.post = post }
        }
        .onChange(of: home.updatedComment) { _, comment in if let comment { model.update(comment) } }
        .onChange(of: home.updatedBan) { _, ban in if let ban { model.apply(ban) } }
    }

    /// Who posted it, the title, its tags and flags.
    private var titleBlock: some View {
        let post = model.post
        return VStack(alignment: .leading, spacing: 8) {
            PostByline(post: post)
            Text(post.title)
                .font(.title3.weight(.semibold))
                .lineLimit(isVisual ? 4 : 8)
                .fixedSize(horizontal: false, vertical: true)
            if !post.tags.isEmpty {
                PostTagList(tags: post.tags)
            }
            if post.needsNSFWGuard || post.isFeaturedInCommunity || post.isLocked || post.isRemoved {
                PostFlags(post: post)
            }
        }
        .padding(.horizontal, 16)
    }

    private var media: some View {
        let post = model.post
        return PostMediaView(post: post, blurNSFW: app.nsfw.blurs(post, in: place) && post.needsNSFWGuard,
                             media: post.media, edgeToEdge: true, opensFullScreen: true)
    }

    private var actionBar: some View {
        PostActionBar(
            post: model.post,
            onVote: { vote in if app.requireSignIn() { Task { await model.vote(vote, using: app.client) } } },
            onSave: { if app.requireSignIn() { Task { await model.toggleSave(using: app.client) } } },
            onComments: { showsComments = true }
        )
        .padding(.horizontal, 16)
    }

    /// The picture or video in the middle of the page, who posted it and the title under
    /// it, just over the buttons.
    private var visualLayout: some View {
        VStack(alignment: .leading, spacing: 12) {
            media
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Group {
                titleBlock
                if let bodyText {
                    BodyPreview(text: bodyText, cap: max(pageHeight * 0.2, 80)) { onReadMore(model.post) }
                        .padding(.horizontal, 16)
                }
            }
            // The words get their room first; the media takes what is left.
            .layoutPriority(1)
            actionBar
        }
    }

    /// A link or text post: read from the top, its parts set apart by faint lines.
    private var readingLayout: some View {
        VStack(alignment: .leading, spacing: 14) {
            titleBlock
            if case .link = model.post.media {
                media
            }
            if let bodyText {
                FaintLine()
                BodyPreview(text: bodyText) { onReadMore(model.post) }
                    .padding(.horizontal, 16)
            }
            Spacer(minLength: 0)
            FaintLine()
            actionBar
        }
    }

}

/// A thin, quiet line between the parts of a post.
private struct FaintLine: View {
    var body: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.25))
            .frame(height: 0.5)
            .padding(.horizontal, 16)
            .accessibilityHidden(true)
    }
}

/// The start of a post's text, as much as fits, with "Read more" when it doesn't all fit.
private struct BodyPreview: View {
    let text: String
    /// The most room it takes under a picture; without one it takes what is left.
    var cap: CGFloat?
    let onReadMore: () -> Void

    @State private var fullHeight: CGFloat = 0
    @State private var shownHeight: CGFloat = 0

    private var isCut: Bool { fullHeight > shownHeight + 1 }

    var body: some View {
        MarkdownView(text)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullHeight = $0 }
            // A minimum of zero: the frame takes the room it is given, not the text's height.
            // No taller than the text itself, so a short text leaves no gap below it.
            .frame(maxWidth: .infinity, minHeight: cap.map { min(fullHeight, $0) } ?? 0,
                   maxHeight: cap.map { min(fullHeight, $0) } ?? (fullHeight > 0 ? fullHeight : .infinity),
                   alignment: .topLeading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { shownHeight = $0 }
            .clipped()
            .overlay(alignment: .bottom) {
                if isCut {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [Color(.systemBackground).opacity(0), Color(.systemBackground)],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: 48)
                            .allowsHitTesting(false)
                        Button(action: onReadMore) {
                            Text("Read more")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.tint)
                        .background(Color(.systemBackground))
                    }
                }
            }
    }
}

/// The whole text of a post, from "Read more".
private struct PostTextView: View {
    let post: Post

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PostByline(post: post)
                Text(post.title)
                    .font(.title3.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                if let body = post.body {
                    MarkdownView(body)
                        .textSelection(.enabled)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toolbarVisibility(.hidden, for: .tabBar)
        .navigationTitle("c/\(post.community.name)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                CommunityTitle(community: post.community)
            }
        }
    }
}

/// The top bar's title on a post: the community, its server small beneath. Opens the community.
private struct CommunityTitle: View {
    @Environment(\.openRoute) private var openRoute
    let community: Community

    var body: some View {
        Button { openRoute(.community(community)) } label: {
            VStack(spacing: 0) {
                Text("c/\(community.name)")
                    .font(.headline)
                    .foregroundStyle(.primary)
                if let host = community.host {
                    Text(host)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityHint("Opens the community")
    }
}

/// Who posted and when, over the title: the community is already in the top bar,
/// and the person's server shows on their profile.
private struct PostByline: View {
    @Environment(\.openRoute) private var openRoute
    let post: Post

    var body: some View {
        Button { openRoute(.person(post.creator)) } label: {
            HStack(spacing: 8) {
                AvatarView(url: post.creator.avatarURL, name: post.creator.name, size: 24)
                    .accessibilityHidden(true)
                Text(verbatim: "u/\(post.creator.name)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if post.creator.isModerator {
                    Image(systemName: "shield.fill").foregroundStyle(.green).font(.caption)
                }
                if post.creator.isAdmin {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(.red).font(.caption)
                }
                if post.creator.isBot {
                    Image(systemName: "cpu").font(.caption).foregroundStyle(.secondary)
                }
                NoteMark(person: post.creator)
                Text(verbatim: "· \(post.published.shortAge)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the profile")
    }
}

extension View {
    /// Lets a comment button below open the post's comments over this screen, without
    /// opening the post first.
    func commentsSheet() -> some View {
        modifier(CommentsPresenter())
    }
}

private struct CommentsPresenter: ViewModifier {
    @State private var post: Post?

    func body(content: Content) -> some View {
        content
            .environment(\.openComments) { post = $0 }
            .sheet(item: $post) { post in
                StandaloneComments(post: post)
                    .appAccent()
            }
    }
}

/// The comments sheet for a post that isn't open: keeps its own copy of the post.
private struct StandaloneComments: View {
    @State private var model: PostDetailModel

    init(post: Post) {
        _model = State(initialValue: PostDetailModel(post: post))
    }

    var body: some View {
        CommentsSheet(model: model)
    }
}

/// A post's comments, over the post: half the screen, pulled up for all of it.
private struct CommentsSheet: View {
    @Bindable var model: PostDetailModel

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var composer: CommentComposerTarget?
    // Profiles and communities opened from a comment open in here, above the post.
    @State private var path: [HomeRoute] = []

    private func load() async {
        model.collapsesBots = app.display.collapseBotComments
        await model.load(using: app.client)
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                list
                    // A single thread: bring it into view once it loads.
                    .onChange(of: model.isLoading) { wasLoading, isLoading in
                        guard wasLoading, !isLoading, let focus = model.focus else { return }
                        withAnimation { proxy.scrollTo("focus-\(focus.id)", anchor: .top) }
                    }
            }
            .navigationTitle("Comments")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
            .homeRouteDestinations()
        }
        // Pulling down at the top moves the sheet; screens opened in here leave room at its edge.
        .environment(\.isInSheet, true)
        .routes(into: $path)
        .imageViewer()
        .commentsSheet()
        // Plain black (or white) behind the comments: glass under text tires the eyes.
        .plainSheet()
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        // Swiping moves the sheet first, as elsewhere in iOS: up to full height, and back down
        // from the top of the list. With .scrolls only the very top edge could move it.
        .presentationContentInteraction(.resizes)
    }

    private var list: some View {
        List {
            HStack {
                Menu {
                    Picker("Sort comments", selection: $model.sort) {
                        ForEach(CommentSort.allCases, id: \.self) { sort in
                            Text(sort.title).tag(sort)
                        }
                    }
                } label: {
                    MenuChip(title: model.sort.title, systemImage: "arrow.up.arrow.down")
                }
                .tint(.primary)
                .accessibilityLabel("Sort comments")
                Spacer()
                Text("\(model.post.commentCount) comments")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)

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
                    .listRowBackground(Color.clear)
                .accessibilityHint("Shows every comment on the post")
                .id("focus-\(focus.id)")
            }

            if model.isLoading && model.tree.isEmpty {
                HStack { Spacer(); ProgressView(); Spacer() }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .padding()
            } else if model.tree.isEmpty && model.error == nil {
                Text("No comments yet.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

            ForEach(model.visibleComments) { node in
                CommentRow(
                    node: node,
                    isCollapsed: model.collapsed.contains(node.id),
                    isLoadingReplies: model.loadingReplies.contains(node.id),
                    canLoadReplies: !model.exhausted.contains(node.id),
                    isMine: app.isMe(node.comment.creator),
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
                .listRowBackground(model.focus?.id == node.id ? Color.accentColor.opacity(0.08) : Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .rowSheets()
        .safeAreaInset(edge: .bottom) { commentBar }
        .sheet(item: $composer) { target in
            CommentComposer(target: target) { saved in
                if case .edit = target { model.update(saved) } else { model.add(saved) }
            }
        }
        .refreshableOutsideSheets { await load() }
        .task(id: model.sort) { await load() }
        .alert(
            "Something went wrong",
            isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.clearError() } }),
            actions: { Button("OK") { model.clearError() } },
            message: { Text(model.error ?? "") }
        )
    }

    @ViewBuilder
    private var commentBar: some View {
        if model.post.isLocked {
            Label("Comments are locked", systemImage: "lock.fill")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .glassBackground(in: Capsule())
                .padding(.bottom, 8)
        } else {
            Button {
                if app.requireSignIn() { composer = .replyToPost(model.post) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                    Text("Add a comment")
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .glassBackground(in: Capsule())
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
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
                    // Picture and name together: one target big enough for a thumb.
                    Button { openRoute(.person(comment.creator)) } label: {
                        HStack(spacing: 8) {
                            PersonAvatarView(person: comment.creator, size: 26)
                            Text(comment.creator.shownName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(comment.isDistinguished ? .green : .primary)
                                .lineLimit(1)
                        }
                        .frame(minHeight: 34)
                        .contentShape(Rectangle())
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
                        .font(.footnote)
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
                        .font(.footnote.bold())
                        .foregroundStyle(.secondary)
                    }
                    if app.showsScores {
                        Text(comment.score.compact)
                            .font(.footnote.monospacedDigit())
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
                                    MarkdownView(comment.content, font: .body)
                                }
                            }
                        } else if comment.isDeleted {
                            Text("Deleted by its author").italic()
                        } else if app.isHidden(comment.creator) {
                            Text("From someone you blocked").italic()
                        } else {
                            MarkdownView(comment.content, font: .body)
                        }
                    }
                    .font(.body)
                    .foregroundStyle(comment.isRemoved || comment.isDeleted || app.isHidden(comment.creator) ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 4) {
                        Button { onVote(.up) } label: {
                            Image(systemName: comment.myVote == .up ? "arrowshape.up.fill" : "arrowshape.up")
                                .foregroundStyle(comment.myVote == .up ? Color.upvote : .secondary)
                                .actionTarget()
                        }
                        .accessibilityLabel("Upvote")
                        Button { onVote(.down) } label: {
                            Image(systemName: comment.myVote == .down ? "arrowshape.down.fill" : "arrowshape.down")
                                .foregroundStyle(comment.myVote == .down ? Color.downvote : .secondary)
                                .actionTarget()
                        }
                        .accessibilityLabel("Downvote")
                        if offersReply {
                            Button(action: onReply) {
                                Image(systemName: "arrowshape.turn.up.left")
                                    .foregroundStyle(.secondary)
                                    .actionTarget()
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
                    .font(.body)
                    .buttonStyle(.borderless)
                    // The first button's tap area reaches past the text's edge; line its icon up instead.
                    .padding(.leading, -12)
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

private extension View {
    /// An icon in a comment's action row: drawn small, tapped like a full-size button.
    func actionTarget() -> some View {
        frame(minWidth: 44, minHeight: 36).contentShape(Rectangle())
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

