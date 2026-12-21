import SwiftUI
import OpenLemmyKit

/// A person's profile: banner, picture, name, bio, numbers, then their posts and comments.
struct ProfileView<TopBar: View>: View {
    let isMe: Bool
    /// Shown in the header until the full profile arrives.
    let person: Person?
    var reloadToken = 0
    var onEdit: () -> Void = {}
    @ViewBuilder var topBar: (ProfileModel) -> TopBar

    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @Environment(\.openRoute) private var openRoute
    @State private var model: ProfileModel

    init(
        personID: Int, isMe: Bool, person: Person? = nil, reloadToken: Int = 0, onEdit: @escaping () -> Void = {},
        @ViewBuilder topBar: @escaping (ProfileModel) -> TopBar
    ) {
        self.isMe = isMe
        self.person = person
        self.reloadToken = reloadToken
        self.onEdit = onEdit
        self.topBar = topBar
        _model = State(initialValue: ProfileModel(personID: personID))
    }

    var body: some View {
        List {
            ProfileHeader(profile: model.profile, fallback: person ?? (isMe ? app.me?.person : nil), isMe: isMe, onEdit: onEdit, onEditNote: model.editNote) { tab in
                withAnimation(.snappy) { model.tab = tab }
            }
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)

            ProfileTabBar(selection: $model.tab)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)

            switch model.tab {
            case .posts: postsSection
            case .comments: commentsSection
            case .about: aboutSection
            }
        }
        .listStyle(.plain)
        .rowSheets()
        .ignoresSafeArea(.container, edges: .top)
        .topFade(after: 160)
        .overlay(alignment: .top) { topBar(model).padding(.horizontal, 16).clearOfSheetEdge() }
        .toolbar(.hidden, for: .navigationBar)
        .refreshableOutsideSheets { await model.load(using: app.client) }
        .sheet(item: $model.editingNote) { target in
            PersonNoteEditor(target: target, onSaved: model.noteSaved)
        }
        .task(id: reloadToken) { await model.load(using: app.client) }
        .task(id: model.tab) { await model.loadTabIfNeeded(using: app.client) }
        .onChange(of: home.updatedPost) { _, post in if let post { model.postChanged(post) } }
    }

    // MARK: Tabs

    @ViewBuilder
    private var postsSection: some View {
        let feed = model.posts
        ForEach(feed.posts) { post in
            ZStack {
                NavigationLink(value: HomeRoute.feedPost(post, FeedRef(feed))) { EmptyView() }.opacity(0)
                PostCard(
                    post: post,
                    blurNSFW: app.nsfw.blurs(post, in: .list),
                    onVote: { vote in if app.requireSignIn() { Task { await feed.vote(post, vote, using: app.client) } } },
                    onSave: { if app.requireSignIn() { Task { await feed.toggleSave(post, using: app.client) } } },
                    onOpenMedia: { openRoute(.feedMedia(post, FeedRef(feed))) }
                )
            }
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .task { await feed.loadMoreIfNeeded(current: post, using: app.client) }
        }
        status(isLoading: feed.isLoading, isEmpty: feed.posts.isEmpty, error: feed.error ?? model.error, empty: isMe ? "You haven't posted yet" : "No posts yet")
    }

    @ViewBuilder
    private var commentsSection: some View {
        let page = model.comments
        ForEach(page.comments) { comment in
            NavigationLink(value: HomeRoute.commentThread(comment)) {
                ProfileCommentRow(comment: comment)
            }
            .task { await page.loadMoreIfNeeded(current: comment, using: app.client) }
        }
        status(isLoading: page.isLoading || !page.hasLoaded && page.error == nil, isEmpty: page.comments.isEmpty, error: page.error ?? model.error, empty: isMe ? "You haven't commented yet" : "No comments yet")
    }

    @ViewBuilder
    private var aboutSection: some View {
        if let profile = model.profile {
            ProfileAbout(profile: profile)
                .listRowSeparator(.hidden)
        } else if let error = model.error {
            Text(error).foregroundStyle(.secondary).listRowSeparator(.hidden)
        }
    }

    @ViewBuilder
    private func status(isLoading: Bool, isEmpty: Bool, error: String?, empty: LocalizedStringKey) -> some View {
        if isLoading {
            HStack { Spacer(); ProgressView(); Spacer() }
                .padding()
                .listRowSeparator(.hidden)
        } else if isEmpty, let error {
            Text(error).foregroundStyle(.secondary).padding().listRowSeparator(.hidden)
        } else if isEmpty {
            ContentUnavailableView(empty, systemImage: "text.page")
                .listRowSeparator(.hidden)
        }
    }
}

// MARK: - Header

struct ProfileHeader: View {
    let profile: PersonProfile?
    /// Shown while the profile loads, so the name and picture appear right away.
    let fallback: Person?
    let isMe: Bool
    let onEdit: () -> Void
    let onEditNote: () -> Void
    let onSelectTab: (ProfileModel.Tab) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var colorScheme
    /// A thin ring, only when the picture's edge would melt into the banner or the page.
    @State private var ring: Color?

    private var person: Person? { profile?.person ?? fallback }
    private var avatarURL: URL? { isMe || app.display.showAvatars ? person?.avatarURL : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            banner
            VStack(alignment: .leading, spacing: 12) {
                AvatarView(url: avatarURL, name: person?.name ?? "?", size: 88)
                    .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 4))
                    .overlay {
                        if let ring { Circle().stroke(ring, lineWidth: 1.5) }
                    }
                    .padding(.top, -56)
                    .task(id: "\(avatarURL?.absoluteString ?? "")|\(profile?.bannerURL?.absoluteString ?? "")|\(colorScheme)") {
                        guard let avatarURL else { ring = nil; return }
                        let page = UIColor.systemBackground.resolvedColor(
                            with: UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light))
                        ring = await EdgeContrast.ring(avatar: avatarURL, banner: profile?.bannerURL, page: page)
                    }

                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(person?.shownName ?? " ")
                        .font(.title.bold())
                        .lineLimit(2)
                    if isMe {
                        Button("Edit", action: onEdit)
                            .font(.subheadline.weight(.semibold))
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .tint(.primary)
                    }
                }

                if let person {
                    HStack(spacing: 6) {
                        Text(handle(person))
                        if person.isAdmin {
                            Label("Admin", systemImage: "checkmark.seal.fill").foregroundStyle(.red)
                        }
                        if person.isBot {
                            Label("Bot", systemImage: "cpu")
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .labelStyle(.titleAndIcon)
                }

                if let bio = profile?.bio {
                    MarkdownView(bio, font: .subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let note = profile?.person.note {
                    Button(action: onEditNote) {
                        Label {
                            // Verbatim: your own text.
                            Text(verbatim: note).lineLimit(4).multilineTextAlignment(.leading)
                        } icon: {
                            Image(systemName: "note.text")
                        }
                        .font(.subheadline)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.yellow.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Your private note. Opens it for editing")
                }

                if let profile {
                    stats(profile)
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 8)
    }

    private func handle(_ person: Person) -> String {
        if let host = person.actorID?.host() { "u/\(person.name)@\(host)" } else { "u/\(person.name)" }
    }

    private var banner: some View {
        LinearGradient(
            colors: [Color.accentColor.opacity(0.85), Color.indigo.opacity(0.55), Color(.systemBackground)],
            startPoint: .top, endPoint: .bottom
        )
        .frame(height: 210)
        .frame(maxWidth: .infinity)
        // In an overlay, so a wide picture fills the banner without widening the page.
        .overlay {
            if let url = profile?.bannerURL {
                RemoteImage(url: url, maxSize: 700) { phase in
                    // Never an empty view: SwiftUI would not start loading the picture.
                    if let image = phase.image { image.resizable().scaledToFill() } else { Color.clear }
                }
            }
        }
        .clipped()
    }

    private func stats(_ profile: PersonProfile) -> some View {
        HStack(spacing: 0) {
            stat(profile.postCount.compact, "Posts") { onSelectTab(.posts) }
            Divider().frame(height: 36)
            stat(profile.commentCount.compact, "Comments") { onSelectTab(.comments) }
            Divider().frame(height: 36)
            stat(profile.joined?.shortAge ?? "–", "Account age") { onSelectTab(.about) }
            Divider().frame(height: 36)
            stat("\(profile.moderates.count)", "Moderating") { onSelectTab(.about) }
        }
        .padding(.vertical, 6)
        .overlay(alignment: .top) { HairLine() }
    }

    private func stat(_ value: String, _ label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(value).font(.title3.bold()).monospacedDigit()
                Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Tabs

struct ProfileTabBar: View {
    @Binding var selection: ProfileModel.Tab

    var body: some View {
        UnderlineTabBar(selection: $selection) { LocalizedStringKey($0.title) }
    }
}

// MARK: - Rows

/// A comment shown on its own, with the post it belongs to.
struct ProfileCommentRow: View {
    let comment: Comment

    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let context = comment.context {
                HStack(spacing: 4) {
                    if let community = context.community {
                        Text("c/\(community.name)").fontWeight(.semibold)
                        Text("·")
                    }
                    Text(context.postTitle).lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Group {
                if comment.isRemoved {
                    Text("Removed by a moderator").italic().foregroundStyle(.secondary)
                } else if comment.isDeleted {
                    Text("Deleted").italic().foregroundStyle(.secondary)
                } else {
                    MarkdownView(comment.content, font: .subheadline)
                }
            }
            .lineLimit(8)
            HStack(spacing: 12) {
                if app.showsScores { Label(comment.score.compact, systemImage: "arrowshape.up") }
                Text(comment.published.shortAge)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

struct ProfileAbout: View {
    let profile: PersonProfile

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let joined = profile.joined {
                row("Joined", value: joined.formatted(date: .long, time: .omitted), systemImage: "calendar")
            }
            if let host = profile.person.actorID?.host() {
                row("Instance", value: host, systemImage: "server.rack")
            }
            if let matrix = profile.matrixID {
                row("Matrix", value: matrix, systemImage: "bubble.left.and.text.bubble.right")
            }
            if profile.isBanned {
                Label("Banned on this instance", systemImage: "nosign").foregroundStyle(.red)
            }
            if !profile.moderates.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Moderator of").font(.headline)
                    ForEach(profile.moderates) { community in
                        NavigationLink(value: HomeRoute.community(community)) {
                            CommunityRow(community: community, iconSize: 28)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.vertical, 8)
    }

    private func row(_ title: LocalizedStringKey, value: String, systemImage: String) -> some View {
        HStack {
            Label(title, systemImage: systemImage).foregroundStyle(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }
}
