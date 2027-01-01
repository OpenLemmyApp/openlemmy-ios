import SwiftUI
import OpenLemmyKit

/// A community page: banner with glass buttons over it, icon, name, join button and
/// summary, then the community's posts or its about page (rules, numbers, moderators).
struct CommunityView: View {
    let community: Community

    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openRoute) private var openRoute
    @State private var model: CommunityPageModel
    @State private var isComposing = false
    @State private var blocking: BlockTarget?
    @State private var reporting: ReportTarget?
    @State private var purging: PurgeSubject?
    @State private var removing: CommunityRemovalTarget?
    @State private var error: String?

    init(community: Community) {
        self.community = community
        _model = State(initialValue: CommunityPageModel(community: community))
    }

    /// The freshest copy: the one from the community page once it has loaded.
    private var shown: Community { model.details?.community ?? community }
    private var isBlocked: Bool { app.me?.blockedCommunityIDs.contains(community.id) ?? false }
    /// The block of the whole instance that hides this community, if there is one.
    private var instanceBlock: BlockedInstance? { app.me?.instanceBlock(hiding: shown) }

    var body: some View {
        if app.hidesAsNSFW(shown) { NSFWHiddenView() } else { page }
    }

    private var page: some View {
        List {
            CommunityHeader(
                community: shown,
                details: model.details,
                isChangingFollow: model.isChangingFollow,
                onFollow: toggleFollow
            )
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)

            UnderlineTabBar(selection: $model.tab) { $0.title }
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)

            switch model.tab {
            case .posts: postsSection
            case .about: aboutSection
            }
        }
        .listStyle(.plain)
        .rowSheets()
        .environment(\.shownCommunityID, community.id)
        .ignoresSafeArea(.container, edges: .top)
        .topFade(after: 150)
        .overlay(alignment: .top) { topBar.padding(.horizontal, 16).clearOfSheetEdge() }
        .toolbar(.hidden, for: .navigationBar)
        .refreshableOutsideSheets { await model.load(using: app.client) }
        .task { await model.loadIfNeeded(using: app.client) }
        .onChange(of: home.updatedPost) { _, post in if let post { model.feed.replace(post) } }
        .onChange(of: home.updatedBan) { _, ban in if let ban { model.feed.apply(ban) } }
        .onChange(of: home.communityChanges) { Task { await model.loadDetails(using: app.client) } }
        // Blocking also leaves the community: show the new member count and Join button.
        .onChange(of: isBlocked) { Task { await model.loadDetails(using: app.client) } }
        .sheet(isPresented: $isComposing) {
            PostComposer(community: shown) { _ in Task { await model.feed.reload(using: app.client) } }
        }
        .blockConfirmation($blocking, app: app) { error = $0 }
        .sheet(item: $reporting) { ReportSheet(target: $0) }
        .sheet(item: $removing) { target in
            RemoveCommunitySheet(target: target) { home.communityChanged() }
        }
        .sheet(item: $purging) { subject in
            PurgeSheet(subject: subject) {
                home.communityChanged()
                dismiss()
            }
        }
        .alert("Something went wrong", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack {
            GlassIconButton("Back", systemImage: "chevron.left") { dismiss() }
            Spacer()
            HStack(spacing: 0) {
                Button {
                    openRoute(.communitySearch(shown))
                } label: {
                    barIcon("magnifyingglass")
                }
                .accessibilityLabel("Search this community")

                Button {
                    if app.requireSignIn() { isComposing = true }
                } label: {
                    barIcon("plus")
                }
                .accessibilityLabel("New post in this community")

                if let link = shown.actorID {
                    ShareLink(item: link) { barIcon("square.and.arrow.up") }
                        .accessibilityLabel("Share community")
                }

                Menu { menuItems } label: { barIcon("ellipsis") }
                    .accessibilityLabel("More")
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

    @ViewBuilder
    private var menuItems: some View {
        switch model.subscription {
        case .subscribed:
            Button("Leave community", systemImage: "minus.circle") { toggleFollow() }
        case .pending:
            Button("Cancel join request", systemImage: "xmark.circle") { toggleFollow() }
        case .notSubscribed:
            Button("Join community", systemImage: "plus.circle") { toggleFollow() }
        }

        if app.canModerate(shown) {
            Button("Moderator tools", systemImage: "shield") { openRoute(.manageCommunity(shown)) }
        }
        Button("About this community", systemImage: "info.circle") {
            withAnimation(.snappy) { model.tab = .about }
        }
        Button("Moderation log", systemImage: "list.bullet.rectangle") {
            openRoute(.modlog(shown))
        }

        if app.client?.hasNotificationSettings == true, app.activeAccount?.isGuest == false, let details = model.details {
            NotificationsMenu(
                modes: CommunityNotifications.allCases, current: details.notifications, title: \.title,
                joins: !shown.isLocal && details.subscription == .notSubscribed,
                onPick: setNotifications
            )
        }

        if let moderators = model.details?.moderators, !moderators.isEmpty {
            // Lemmy has no shared moderator inbox; a message goes to one moderator.
            Menu {
                ForEach(moderators) { moderator in
                    Button(moderator.shownName) {
                        if app.requireSignIn() { openRoute(.conversation(moderator)) }
                    }
                }
            } label: {
                Label("Message a moderator", systemImage: "envelope")
            }
        }

        Divider()

        if app.client?.hasCommunityReports == true, !app.canModerate(shown) {
            Button("Report community", systemImage: "flag", role: .destructive) {
                if app.requireSignIn() { reporting = .community(shown) }
            }
        }
        if isBlocked {
            Button("Unblock c/\(shown.name)", systemImage: "eye") { unblock() }
        } else {
            Button("Block c/\(shown.name)", systemImage: "nosign", role: .destructive) {
                if app.requireSignIn() { blocking = .community(shown) }
            }
        }
        if app.isAdmin {
            if shown.isRemoved {
                Button("Restore community…", systemImage: "arrow.uturn.backward") {
                    removing = CommunityRemovalTarget(community: shown, removes: false)
                }
            } else {
                Button("Remove community…", systemImage: "xmark.bin", role: .destructive) {
                    removing = CommunityRemovalTarget(community: shown)
                }
            }
            Button("Purge community…", systemImage: "trash.slash", role: .destructive) { purging = .community(shown) }
        }
        if let instanceBlock {
            Button("Unblock \(instanceBlock.host)", systemImage: "server.rack") { unblock(instanceBlock) }
        } else if let instance = app.blockableInstance(id: shown.instanceID, host: shown.host) {
            Button("Block \(instance.host)", systemImage: "server.rack", role: .destructive) {
                if app.requireSignIn() { blocking = .instance(instance) }
            }
        }
    }

    // MARK: Tabs

    @ViewBuilder
    private var postsSection: some View {
        let feed = model.feed
        if isBlocked {
            ContentUnavailableView {
                Label("You blocked this community", systemImage: "nosign")
            } description: {
                Text("Its posts are hidden everywhere in the app.")
            } actions: {
                Button("Unblock") { unblock() }
            }
            .listRowSeparator(.hidden)
        } else if let instanceBlock {
            ContentUnavailableView {
                Label("You blocked \(instanceBlock.host)", systemImage: "server.rack")
            } description: {
                Text("This community is on that instance, so its posts are hidden.")
            } actions: {
                Button("Unblock \(instanceBlock.host)") { unblock(instanceBlock) }
            }
            .listRowSeparator(.hidden)
        } else {
            FeedControls(feed: feed)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)

            if let tags = model.details?.tags, !tags.isEmpty {
                TagFilterBar(tags: tags, selected: feed.tagID) { tag in
                    feed.tagID = tag
                    Task { await feed.reload(using: app.client) }
                }
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
            }

            ForEach(feed.posts.filter { !app.isHidden($0) }) { post in
                ZStack {
                    NavigationLink(value: HomeRoute.feedPost(post, FeedRef(feed))) { EmptyView() }.opacity(0)
                    PostCard(
                        post: post,
                        blurNSFW: app.nsfw.blurs(post, in: .chosen),
                        onVote: { vote in if app.requireSignIn() { Task { await feed.vote(post, vote, using: app.client) } } },
                        onSave: { if app.requireSignIn() { Task { await feed.toggleSave(post, using: app.client) } } },
                        onOpenMedia: { openRoute(.feedMedia(post, FeedRef(feed))) }
                    )
                }
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .task { await feed.loadMoreIfNeeded(current: post, using: app.client) }
            }

            if feed.isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
                    .padding()
                    .listRowSeparator(.hidden)
            } else if feed.posts.isEmpty, let error = feed.error {
                ContentUnavailableView {
                    Label("Couldn't load posts", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try again") { Task { await feed.reload(using: app.client) } }
                }
                .listRowSeparator(.hidden)
            } else if feed.posts.isEmpty, feed.reachedEnd {
                if feed.leftOutRead {
                    NoUnreadPostsView()
                        .listRowSeparator(.hidden)
                } else {
                    ContentUnavailableView("No posts yet", systemImage: "text.page")
                        .listRowSeparator(.hidden)
                }
            }
        }
    }

    @ViewBuilder
    private var aboutSection: some View {
        if let details = model.details {
            CommunityAbout(details: details)
                .listRowSeparator(.hidden)
        } else if let error = model.error {
            ContentUnavailableView {
                Label("Couldn't load this community", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button("Try again") { Task { await model.load(using: app.client) } }
            }
            .listRowSeparator(.hidden)
        } else {
            HStack { Spacer(); ProgressView(); Spacer() }
                .padding()
                .listRowSeparator(.hidden)
        }
    }

    // MARK: Actions

    private func toggleFollow() {
        guard app.requireSignIn() else { return }
        let follow = model.subscription == .notSubscribed
        Task {
            do {
                try await model.setFollow(follow, community: shown, app: app)
            } catch {
                self.error = error.shownMessage
            }
        }
    }

    private func setNotifications(_ mode: CommunityNotifications) {
        Task {
            do {
                try await model.setNotifications(mode, community: shown, app: app)
            } catch {
                self.error = error.shownMessage
            }
        }
    }

    private func unblock(_ instance: BlockedInstance) {
        Task {
            do {
                try await app.unblock(instance)
                await model.feed.reload(using: app.client)
            } catch {
                self.error = error.shownMessage
            }
        }
    }

    private func unblock() {
        Task {
            do {
                try await app.unblock(shown)
                await model.feed.reload(using: app.client)
            } catch {
                self.error = error.shownMessage
            }
        }
    }
}

// MARK: - Model

@MainActor
@Observable
final class CommunityPageModel {
    enum Tab: Hashable, CaseIterable {
        case posts, about

        var title: LocalizedStringKey {
            switch self {
            case .posts: "Posts"
            case .about: "About"
            }
        }
    }

    let communityID: Int
    let feed: FeedModel
    var details: CommunityDetails?
    var error: String?
    var tab: Tab = .posts
    var isChangingFollow = false
    private var hasLoaded = false

    init(community: Community) {
        communityID = community.id
        feed = FeedModel(listing: .all, community: .id(community.id))
    }

    var subscription: SubscriptionState { details?.subscription ?? .notSubscribed }

    func loadIfNeeded(using client: (any LemmyClient)?) async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await load(using: client)
    }

    func load(using client: (any LemmyClient)?) async {
        guard let client else { return }
        error = nil
        async let posts: Void = feed.reload(using: client)
        do {
            details = try await client.community(id: communityID)
        } catch {
            self.error = error.shownMessage
        }
        await posts
    }

    /// Only the details; a failure keeps what is shown.
    func loadDetails(using client: (any LemmyClient)?) async {
        if let fresh = try? await client?.community(id: communityID) { details = fresh }
    }

    func setNotifications(_ mode: CommunityNotifications, community: Community, app: AppModel) async throws {
        guard let client = app.client else { throw LemmyError.notLoggedIn }
        try await client.setNotifications(mode, communityID: communityID)
        details?.notifications = mode
        if mode.joinsRemoteCommunity {
            app.joinedForNotifications(community)
            // The instance may have joined it just now.
            if let fresh = try? await client.community(id: communityID) { details = fresh }
        }
    }

    func setFollow(_ follow: Bool, community: Community, app: AppModel) async throws {
        isChangingFollow = true
        defer { isChangingFollow = false }
        try await app.follow(community, follow)
        // A community on another instance can stay "pending" until that instance answers,
        // so ask the server rather than guess.
        if let client = app.client, let fresh = try? await client.community(id: communityID) {
            details = fresh
        } else {
            details?.subscription = follow ? .subscribed : .notSubscribed
        }
    }
}

// MARK: - Header

struct CommunityHeader: View {
    let community: Community
    let details: CommunityDetails?
    let isChangingFollow: Bool
    let onFollow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            banner
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .bottom) {
                    AvatarView(url: community.iconURL, name: community.name, size: 80)
                        .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 4))
                    Spacer()
                    followButton
                }
                .padding(.top, -48)

                Text(community.title)
                    .font(.title.bold())
                    .lineLimit(2)

                HStack(spacing: 6) {
                    // Verbatim, so the address is not turned into an email link.
                    Text(verbatim: "!\(community.fullName)")
                    if community.isNSFW {
                        Text("NSFW").fontWeight(.bold).foregroundStyle(.red)
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)

                if let stats = details?.stats {
                    HStack(spacing: 4) {
                        Text(stats.subscribers.compactLabel(one: "1 member") { "\($0) members" })
                        Text(verbatim: "·")
                        Text("\(stats.activeMonth.compact) active this month")
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                } else if let subscribers = community.subscribers {
                    Text(subscribers.compactLabel(one: "1 member") { "\($0) members" })
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if let summary = community.summary?.markdownPreview, !summary.isEmpty {
                    Text(summary)
                        .font(.subheadline)
                        .lineLimit(3)
                        .padding(.top, 2)
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 8)
    }

    private var banner: some View {
        LinearGradient(
            colors: [Color.accentColor.opacity(0.85), Color.teal.opacity(0.5), Color(.systemBackground)],
            startPoint: .top, endPoint: .bottom
        )
        .frame(height: 200)
        .frame(maxWidth: .infinity)
        // In an overlay, so a wide picture fills the banner without widening the page.
        .overlay {
            if let url = community.bannerURL {
                RemoteImage(url: url, maxSize: 700) { phase in
                    // Never an empty view: SwiftUI would not start loading the picture.
                    if let image = phase.image { image.resizable().scaledToFill() } else { Color.clear }
                }
            }
        }
        .clipped()
    }

    @ViewBuilder
    private var followButton: some View {
        if isChangingFollow {
            ProgressView()
                .frame(width: 88, height: 34)
        } else {
            switch details?.subscription ?? .notSubscribed {
            case .notSubscribed:
                Button("Join", action: onFollow)
                    .buttonStyle(.accentProminent)
                    .buttonBorderShape(.capsule)
                    .fontWeight(.semibold)
                    .disabled(details == nil)
            case .subscribed:
                Button("Joined", action: onFollow)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .tint(.primary)
                    .fontWeight(.semibold)
                    .accessibilityHint("Leaves the community")
            case .pending:
                Button("Pending", action: onFollow)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .tint(.secondary)
                    .fontWeight(.semibold)
                    .accessibilityHint("Cancels the join request")
            }
        }
    }
}

// MARK: - About

struct CommunityAbout: View {
    let details: CommunityDetails

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let sidebar = details.sidebar {
                MarkdownView(sidebar, font: .subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("This community has no description.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if details.isBanned {
                Label("You are banned from this community", systemImage: "nosign")
                    .font(.subheadline)
                    .foregroundStyle(.red)
            }
            if details.postingRestrictedToMods {
                Label("Only moderators can post here", systemImage: "lock")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Numbers").font(.headline)
                LazyVGrid(columns: columns, spacing: 10) {
                    stat(details.stats.subscribers, "Members", "person.2")
                    stat(details.stats.posts, "Posts", "text.page")
                    stat(details.stats.comments, "Comments", "bubble.left")
                    stat(details.stats.activeDay, "Active today", "clock")
                    stat(details.stats.activeWeek, "Active this week", "calendar")
                    stat(details.stats.activeMonth, "Active this month", "calendar")
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                if let created = details.created {
                    row("Created", value: created.formatted(date: .long, time: .omitted), systemImage: "birthday.cake")
                }
                if let host = details.community.host {
                    row("Instance", value: host, systemImage: "server.rack")
                }
            }

            if !details.moderators.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Moderators").font(.headline)
                    ForEach(details.moderators) { moderator in
                        NavigationLink(value: HomeRoute.person(moderator)) {
                            HStack(spacing: 10) {
                                PersonAvatarView(person: moderator, size: 32)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(moderator.shownName).font(.subheadline.weight(.medium))
                                    Text(verbatim: "u/\(moderator.fullName)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.vertical, 12)
    }

    private func stat(_ value: Int, _ label: LocalizedStringKey, _ systemImage: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(label, systemImage: systemImage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value.compact)
                .font(.title3.bold())
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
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
