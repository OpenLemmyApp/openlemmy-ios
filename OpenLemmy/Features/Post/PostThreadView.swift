import SwiftUI
import OpenLemmyKit

/// A post read from the top, with its comments right under it, as in Reddit: opened by
/// tapping a post's words in a list. (Tapping its picture or video opens the media view.)
struct PostThreadView: View {
    let place: FeedPlace
    let onChange: (Post) -> Void

    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openRoute) private var openRoute
    @Environment(\.isInSheet) private var isInSheet
    @State private var model: PostDetailModel
    @State private var showsCommunity = false
    @State private var commentsRequests = 0

    init(post: Post, focus: Comment? = nil, place: FeedPlace = .chosen, onChange: @escaping (Post) -> Void) {
        self.place = place
        self.onChange = onChange
        _model = State(initialValue: PostDetailModel(post: post, focus: focus))
    }

    var body: some View {
        if app.hidesAsNSFW(model.post) { NSFWHiddenView() } else { page }
    }

    private var page: some View {
        CommentThreadList(
            model: model,
            showsHome: !isInSheet,
            commentsRequests: commentsRequests,
            onScroll: { offset in
                let past = offset > 120
                if past != showsCommunity { withAnimation(.snappy) { showsCommunity = past } }
            }
        ) {
            PostThreadHeader(
                post: model.post,
                blurNSFW: app.nsfw.blurs(model.post, in: place) && model.post.needsNSFWGuard,
                onVote: { vote in if app.requireSignIn() { Task { await model.vote(vote, using: app.client) } } },
                onSave: { if app.requireSignIn() { Task { await model.toggleSave(using: app.client) } } },
                onComments: { commentsRequests += 1 }
            )
        }
        .topBar { topBar.padding(.horizontal, 16).padding(.bottom, 6).clearOfSheetEdge() }
        .toolbar(.hidden, for: .navigationBar)
        .toolbarVisibility(.hidden, for: .tabBar)
        // Reading the post fresh also marks it read on the instance.
        .task { await model.refreshPost(using: app.client) }
        .onChange(of: model.post) { _, post in onChange(post) }
        // Changes made from the "…" menu (hide, mark read, delete) arrive through Home.
        .onChange(of: home.updatedPost) { _, post in
            guard let post, post.id == model.post.id else { return }
            if post.isDeleted { dismiss() } else if post != model.post { model.post = post }
        }
        .onChange(of: home.updatedComment) { _, comment in if let comment { model.update(comment) } }
        .onChange(of: home.updatedBan) { _, ban in if let ban { model.apply(ban) } }
    }

    // MARK: Top bar

    /// Close on the left; on the right one bubble: search the community, sort the
    /// comments, more, and you. The community shows in the middle once its name has
    /// scrolled away.
    private var topBar: some View {
        HStack(spacing: 8) {
            GlassIconButton("Close", systemImage: "xmark") { dismiss() }

            if showsCommunity {
                Button { openRoute(.community(model.post.community)) } label: {
                    HStack(spacing: 6) {
                        AvatarView(url: model.post.community.iconURL, name: model.post.community.name, size: 22)
                            .accessibilityHidden(true)
                        // A long name drops its "c/" and shrinks a little; if it still doesn't
                        // fit, its middle goes, so both ends stay readable.
                        ViewThatFits(in: .horizontal) {
                            Text(verbatim: "c/\(model.post.community.name)")
                            Text(verbatim: model.post.community.name)
                                .minimumScaleFactor(0.85)
                                .truncationMode(.middle)
                        }
                    }
                    .padding(.leading, 6)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .padding(.trailing, 12)
                    .frame(height: 44)
                    .contentShape(Capsule())
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: "c/\(model.post.community.name)"))
                }
                .buttonStyle(.plain)
                .glassBackground(in: Capsule())
                // Its name first; the bubble of buttons beside it keeps its own size.
                .layoutPriority(1)
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
                .accessibilityHint("Opens the community")
            }

            Spacer(minLength: 0)

            HStack(spacing: 0) {
                Button {
                    openRoute(.communitySearch(model.post.community))
                } label: {
                    barIcon("magnifyingglass")
                }
                .accessibilityLabel("Search c/\(model.post.community.name)")

                Menu {
                    Picker("Sort comments", selection: $model.sort) {
                        ForEach(CommentSort.allCases, id: \.self) { sort in
                            Text(sort.title).tag(sort)
                        }
                    }
                } label: {
                    barIcon("arrow.up.arrow.down")
                }
                .accessibilityLabel("Sort comments")

                PostMenu(post: model.post, inTopBar: true)
                    .frame(width: 42, height: 44)

                if !isInSheet {
                    Button {
                        home.selectedTab = .you
                    } label: {
                        AvatarView(
                            url: app.activeAccount?.avatarURL,
                            name: app.activeAccount?.username ?? app.activeAccount?.host ?? "?",
                            size: 28
                        )
                        .frame(width: 42, height: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("You")
                }
            }
            .padding(.horizontal, 4)
            .glassBackground(in: Capsule())
            .tint(.primary)
        }
    }

    private func barIcon(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: 42, height: 44)
            .contentShape(Rectangle())
    }
}

/// The post at the top of its thread: where and who, the title, the picture, the whole
/// text and the buttons.
struct PostThreadHeader: View {
    let post: Post
    let blurNSFW: Bool
    /// The picture or video, left out where it is already pinned above.
    var showsMedia = true
    /// The community and the person, left out where the top bar already names them.
    var showsSource = true
    let onVote: (Vote) -> Void
    let onSave: () -> Void
    let onComments: () -> Void

    @Environment(\.openRoute) private var openRoute

    private var bodyText: String? {
        guard let body = post.body?.trimmingCharacters(in: .whitespacesAndNewlines), !body.isEmpty else { return nil }
        return body
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if showsSource {
                source
            } else {
                PostByline(post: post)
            }
            Text(post.title)
                .font(.title3.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if !post.tags.isEmpty {
                PostTagList(tags: post.tags)
            }
            if post.needsNSFWGuard || post.isFeaturedInCommunity || post.isLocked || post.isRemoved {
                PostFlags(post: post)
            }
            if showsMedia {
                PostMediaView(post: post, blurNSFW: blurNSFW, media: post.media, opensFullScreen: true)
            }
            if let bodyText {
                MarkdownView(bodyText)
                    .textSelection(.enabled)
            }
            PostActionBar(post: post, onVote: onVote, onSave: onSave, onComments: onComments)
                .padding(.top, 2)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    /// The community with its icon, how long ago, and who posted it under them.
    private var source: some View {
        HStack(spacing: 10) {
            Button { openRoute(.community(post.community)) } label: {
                AvatarView(url: post.community.iconURL, name: post.community.name, size: 36)
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Button { openRoute(.community(post.community)) } label: {
                        Text(verbatim: "c/\(post.community.name)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the community")
                    Text(verbatim: "· \(post.published.shortAge)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Button { openRoute(.person(post.creator)) } label: {
                    HStack(spacing: 4) {
                        Text(verbatim: "u/\(post.creator.name)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if post.creator.isModerator {
                            Image(systemName: "shield.fill").foregroundStyle(.green).font(.caption2)
                        }
                        if post.creator.isAdmin {
                            Image(systemName: "checkmark.seal.fill").foregroundStyle(.red).font(.caption2)
                        }
                        if post.creator.isBot {
                            Image(systemName: "cpu").font(.caption2).foregroundStyle(.secondary)
                        }
                        NoteMark(person: post.creator)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the profile")
            }
            Spacer(minLength: 0)
        }
    }
}

/// A post's comments as a list, with anything (such as the post itself) above them, the
/// sort, and a bubble at the bottom to add one. Used on the post's page, under pinned
/// media, and in the comments sheet.
struct CommentThreadList<Header: View>: View {
    @Bindable var model: PostDetailModel
    /// A button beside the comment bubble that goes back to the Home feed.
    var showsHome = false
    /// Goes up to bring the comments to the top of the screen.
    var commentsRequests = 0
    /// How far the list has scrolled from its top.
    var onScroll: ((CGFloat) -> Void)?
    @ViewBuilder let header: () -> Header

    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @State private var composer: CommentComposerTarget?

    private func load() async {
        model.collapsesBots = app.display.collapseBotComments
        await model.load(using: app.client)
    }

    var body: some View {
        ScrollViewReader { proxy in
            list
                // A single thread: bring it into view once it loads.
                .onChange(of: model.isLoading) { wasLoading, isLoading in
                    guard wasLoading, !isLoading, let focus = model.focus else { return }
                    withAnimation { proxy.scrollTo("focus-\(focus.id)", anchor: .top) }
                }
                .onChange(of: commentsRequests) {
                    withAnimation(.snappy) { proxy.scrollTo("comments", anchor: .top) }
                }
        }
    }

    private var list: some View {
        List {
            header()
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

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
            .id("comments")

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
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
            onScroll?(offset)
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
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

    private var bottomBar: some View {
        HStack(spacing: 10) {
            commentBar
            if showsHome {
                GlassIconButton("Home", systemImage: "house", size: 50) {
                    home.selectedTab = .home
                    home.path = []
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var commentBar: some View {
        if model.post.isLocked {
            Label("Comments are locked", systemImage: "lock.fill")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassBackground(in: Capsule())
        } else {
            Button {
                if app.requireSignIn() { composer = .replyToPost(model.post) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                    Text("Join the conversation")
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 18)
                .frame(height: 50)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .glassBackground(in: Capsule())
            .accessibilityLabel("Add a comment")
        }
    }
}
