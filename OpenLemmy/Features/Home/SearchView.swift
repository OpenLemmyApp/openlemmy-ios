import SwiftUI
import OpenLemmyKit

/// Search posts, comments, communities and people across everything the instance knows
/// about. An address or Lemmy link is looked up and shown first.
struct SearchView: View {
    /// When set, only this community's posts and comments are searched.
    var community: Community? = nil
    /// When set, only what this person wrote is searched.
    var person: Person? = nil

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openRoute) private var openRoute
    @State private var query = ""
    @State private var kind: SearchKind = .all
    @FocusState private var fieldFocused: Bool
    @State private var results = SearchResults()
    @State private var isSearching = false
    @State private var searchTask: Task<Void, Never>?
    @State private var isLoadingMore = false
    @State private var error: String?
    /// What the shown results belong to, so stale results are never shown for a new query.
    @State private var searched: SearchKey?

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var key: SearchKey { SearchKey(term: term, kind: kinds.contains(kind) ? kind : kinds[0]) }

    private var kinds: [SearchKind] {
        community == nil && person == nil
            ? [.all, .posts, .media, .comments, .communities, .people, .links] : [.posts, .media, .comments]
    }

    private var showsResults: Bool {
        term.count >= 2 && !isSearching && searched == key && (error == nil || !results.isEmpty)
    }

    var body: some View {
        // Only results are rows. Hints and the spinner lie over the list: as rows, they
        // changed it twice in a moment when an answer came fast, and it could stay blank.
        List {
            if showsResults { resultRows }
        }
        .overlay { if !showsResults { status } }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Search")
        // Drawn by hand, like Home and profiles. The system search field lives in the
        // navigation bar, and that bar then stayed on screen over the profiles opened from
        // here, which draw their own back button: two back buttons.
        .toolbar(.hidden, for: .navigationBar)
        .topBar { header }
        .onAppear {
            if !kinds.contains(kind) { kind = kinds[0] }
            if query.isEmpty { fieldFocused = true }
        }
        // Not `.task(id: key)`: when letters came fast it sometimes never ran for the last one,
        // and the page stayed blank.
        .onChange(of: key, initial: true) { _, key in
            searchTask?.cancel()
            searchTask = Task { await search(key) }
        }
    }

    /// What shows while there are no results: a hint, the spinner or the error.
    @ViewBuilder
    private var status: some View {
        if term.count < 2 {
            if let person {
                ContentUnavailableView(
                    "Search u/\(person.name)",
                    systemImage: "magnifyingglass",
                    description: Text("Find their posts and comments.")
                )
            } else if let community {
                ContentUnavailableView(
                    "Search c/\(community.name)",
                    systemImage: "magnifyingglass",
                    description: Text("Find posts and comments in this community.")
                )
            } else {
                ContentUnavailableView(
                    "Search Lemmy",
                    systemImage: "magnifyingglass",
                    // Verbatim: the example addresses would otherwise turn into email links.
                    description: Text(verbatim: String(localized: "Find posts, comments, communities and people from across the fediverse. Type an address like !memes@lemmy.world or name@lemmy.ml, or paste a Lemmy link, to go straight to it."))
                )
            }
        } else if let error, !isSearching, searched == key {
            Text(error)
                .foregroundStyle(.secondary)
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            ProgressView()
                .padding(.top, 24)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    // MARK: Results

    @ViewBuilder
    private var resultRows: some View {
        if let resolved = results.resolved {
            Section {
                resolvedRow(resolved)
            } header: {
                Text("Found at that address")
            }
        }
        if results.isEmpty {
            noResults
        }
        if !results.communities.isEmpty {
            section("Communities", show: key.kind == .all && results.communities.count > 3, kind: .communities) {
                ForEach(key.kind == .all ? Array(results.communities.prefix(3)) : results.communities) { community in
                    NavigationLink(value: HomeRoute.community(community)) { CommunityRow(community: community) }
                }
            }
        }
        if !results.people.isEmpty {
            section("People", show: key.kind == .all && results.people.count > 3, kind: .people) {
                ForEach(key.kind == .all ? Array(results.people.prefix(3)) : results.people) { person in
                    NavigationLink(value: HomeRoute.person(person)) { SearchPersonRow(person: person) }
                }
            }
        }
        if key.kind == .media, !results.posts.isEmpty {
            MediaGrid(posts: results.posts) { openRoute(route(to: $0)) }
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
        } else if !results.posts.isEmpty {
            section(key.kind == .links ? "Links" : "Posts", show: false, kind: .posts) {
                ForEach(results.posts) { post in
                    Button { openRoute(route(to: post)) } label: {
                        SearchPostRow(post: post)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        if !results.comments.isEmpty {
            section("Comments", show: false, kind: .comments) {
                ForEach(results.comments) { comment in
                    NavigationLink(value: HomeRoute.commentThread(comment)) { ProfileCommentRow(comment: comment) }
                }
            }
        }
        if results.nextCursor != nil {
            HStack {
                Spacer()
                if isLoadingMore {
                    ProgressView()
                } else {
                    Button("Show more") { Task { await loadMore() } }
                        .buttonStyle(.bordered)
                }
                Spacer()
            }
            .listRowSeparator(.hidden)
            .onAppear { Task { await loadMore() } }
        } else if let error {
            Text(error).font(.footnote).foregroundStyle(.secondary)
        }
    }

    /// Opens a post from the results on a page that moves on through the other results,
    /// fetching more as it nears the end. In "All" the paging mixes kinds, so a post opens
    /// on its own.
    private func route(to post: Post) -> HomeRoute {
        guard key.kind != .all, searched == key else { return .post(post) }
        let term = key.term, kind = key.kind, communityID = community?.id, creatorID = person?.id
        let feed = FeedModel(seed: results.posts, cursor: results.nextCursor) { client, cursor in
            let page = try await client.search(SearchQuery(term: term, kind: kind, communityID: communityID, creatorID: creatorID, cursor: cursor))
            return Page(items: page.posts, nextCursor: page.nextCursor)
        }
        return .feedPost(post, FeedRef(feed))
    }

    /// A titled group of results. In "All", a long group offers its own tab.
    private func section<Rows: View>(_ title: LocalizedStringKey, show seeAll: Bool, kind: SearchKind, @ViewBuilder rows: () -> Rows) -> some View {
        Section {
            rows()
            if seeAll {
                Button("See all") { self.kind = kind }
                    .font(.subheadline.weight(.semibold))
            }
        } header: {
            if key.kind == .all { Text(title) }
        }
    }

    @ViewBuilder
    private func resolvedRow(_ object: ResolvedObject) -> some View {
        switch object {
        // Without its title, which can say as much as the picture.
        case let .post(post) where app.hidesAsNSFW(post):
            NavigationLink(value: HomeRoute.post(post)) { hiddenLabel }
        case let .community(community) where app.hidesAsNSFW(community):
            NavigationLink(value: HomeRoute.community(community)) { hiddenLabel }
        case let .post(post):
            NavigationLink(value: HomeRoute.post(post)) { SearchPostRow(post: post) }
        case let .comment(comment):
            NavigationLink(value: HomeRoute.commentThread(comment)) { ProfileCommentRow(comment: comment) }
        case let .community(community):
            NavigationLink(value: HomeRoute.community(community)) { CommunityRow(community: community) }
        case let .person(person):
            NavigationLink(value: HomeRoute.person(person)) { SearchPersonRow(person: person) }
        case let .multiCommunity(multi):
            NavigationLink(value: HomeRoute.multiCommunity(multi)) { MultiCommunityRow(multi: multi) }
        }
    }

    private var hiddenLabel: some View {
        Label("NSFW content is hidden", systemImage: "eye.slash").foregroundStyle(.secondary)
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                GlassIconButton("Back", systemImage: "chevron.left", size: HomeView.buttonSize) { dismiss() }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                    TextField(person.map { String(localized: "Search u/\($0.name)") }
                              ?? community.map { String(localized: "Search c/\($0.name)") }
                              ?? String(localized: "Search Lemmy"), text: $query)
                        .focused($fieldFocused)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    if !query.isEmpty {
                        Button {
                            query = ""
                            fieldFocused = true
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: HomeView.buttonSize)
                .background(Color(.secondarySystemBackground), in: Capsule())
                .overlay(Capsule().strokeBorder(Color(.separator), lineWidth: 1))
            }
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(kinds, id: \.self) { option in
                        Button {
                            kind = option
                        } label: {
                            Text(option.title)
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .foregroundStyle(key.kind == option ? Color(.systemBackground) : .primary)
                                .background(key.kind == option ? Color.primary : Color(.secondarySystemBackground), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(key.kind == option ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private var noResults: some View {
        Text("Nothing found for “\(term)”.")
            .foregroundStyle(.secondary)
            .listRowSeparator(.hidden)
    }

    private struct SearchKey: Hashable {
        let term: String
        let kind: SearchKind
    }

    // MARK: Loading

    /// Takes the key the task was started for: read inside the task, it could still miss the
    /// last letter typed, and those results would never match what the field says.
    private func search(_ key: SearchKey) async {
        guard key.term.count >= 2, let client = app.client else { return }
        // Wait for typing to pause so every keystroke does not hit the server.
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        isSearching = true
        error = nil
        // A search replaced by a newer one must not stop the newer one's spinner.
        defer { if !Task.isCancelled { isSearching = false } }
        do {
            let found = allowed(try await fetch(key, cursor: nil, using: client))
            guard !Task.isCancelled else { return }
            results = found
            searched = key
        } catch {
            guard !Task.isCancelled else { return }
            results = SearchResults()
            searched = key
            self.error = error.shownMessage
        }
    }

    private func loadMore() async {
        guard !isLoadingMore, let cursor = results.nextCursor, let client = app.client, searched == key else { return }
        let key = key
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let more = try await fetch(key, cursor: cursor, using: client)
            let shown = allowed(more)
            guard searched == key else { return }
            results.posts += shown.posts.filter { post in !results.posts.contains { $0.id == post.id } }
            results.comments += shown.comments.filter { comment in !results.comments.contains { $0.id == comment.id } }
            results.communities += shown.communities.filter { c in !results.communities.contains { $0.id == c.id } }
            results.people += more.people.filter { p in !results.people.contains { $0.id == p.id } }
            results.nextCursor = more.isEmpty && key.kind != .media ? nil : more.nextCursor
        } catch {
            results.nextCursor = nil
            self.error = error.shownMessage
        }
    }

    /// Without the NSFW results, unless the account shows them. What an address points to
    /// stays: its page says why it is hidden.
    private func allowed(_ found: SearchResults) -> SearchResults {
        var found = found
        found.posts.removeAll(where: app.hidesAsNSFW)
        found.communities.removeAll(where: app.hidesAsNSFW)
        let policy = app.nsfw
        found.comments.removeAll(where: policy.hides)
        return found
    }

    private func fetch(_ key: SearchKey, cursor: String?, using client: any LemmyClient) async throws -> SearchResults {
        switch key.kind {
        // These two rank exact names first and look addresses up on other instances.
        case .communities:
            return SearchResults(communities: try await client.searchCommunities(key.term, limit: 30))
        case .people:
            return SearchResults(people: try await client.searchPeople(key.term, limit: 30))
        case .media:
            // Pictures and videos are picked out of ordinary post pages, so one page can hold
            // few. Ask for the largest page Lemmy gives: it takes the server about as long as
            // a small one (measured on lemmy.world, December 2026), where reading on page by
            // page waited for each in turn. A second page only if that one held almost none.
            var found = SearchResults()
            var next = cursor
            for _ in 0..<2 {
                let page = try await client.search(SearchQuery(
                    term: key.term, kind: .media, communityID: community?.id, creatorID: person?.id, cursor: next, limit: 50))
                found.posts += page.posts.filter { post in !found.posts.contains { $0.id == post.id } }
                next = page.nextCursor
                if found.posts.count >= 12 || next == nil { break }
            }
            found.nextCursor = next
            return found
        default:
            return try await client.search(SearchQuery(term: key.term, kind: key.kind, communityID: community?.id, creatorID: person?.id, cursor: cursor))
        }
    }
}

extension SearchKind {
    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .posts: String(localized: "Posts")
        case .comments: String(localized: "Comments")
        case .communities: String(localized: "Communities")
        case .people: String(localized: "People")
        case .links: String(localized: "Links")
        case .media: String(localized: "Media")
        }
    }
}

/// A compact post row for search results.
struct SearchPostRow: View {
    let post: Post

    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                AvatarView(url: post.community.iconURL, name: post.community.name, size: 18)
                Text("c/\(post.community.name)").font(.caption.weight(.semibold))
                Text("· \(post.published.shortAge)").font(.caption).foregroundStyle(.secondary)
            }
            Text(post.title).font(.subheadline.weight(.medium)).lineLimit(3)
            HStack(spacing: 12) {
                if app.showsScores { Label(post.score.compact, systemImage: "arrowshape.up") }
                Label(post.commentCount.compact, systemImage: "bubble.left")
                if post.isNSFW { Text("NSFW").foregroundStyle(.red).bold() }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

/// A person in search results: avatar, name and full address.
struct SearchPersonRow: View {
    let person: Person

    var body: some View {
        HStack(spacing: 12) {
            PersonAvatarView(person: person, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(person.displayName ?? person.name).font(.subheadline.weight(.medium)).lineLimit(1)
                    if person.isBot {
                        Text("BOT").font(.caption2.bold()).foregroundStyle(.secondary)
                    }
                }
                Text("u/\(person.name)\(person.host.map { "@\($0)" } ?? "")")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Picture and video posts from a search, as a grid of squares. A tap opens the post.
private struct MediaGrid: View {
    let posts: [Post]
    let onOpen: (Post) -> Void

    @Environment(AppModel.self) private var app
    private static let perRow = 3

    /// Three squares to a list row. One grid in a single row had to be measured again,
    /// all of it, each time a page arrived, and scrolling stuck there until it was done.
    private struct GridRow: Identifiable {
        let posts: [Post]
        var id: Int { posts[0].id }
    }

    private var rows: [GridRow] {
        stride(from: 0, to: posts.count, by: Self.perRow).map {
            GridRow(posts: Array(posts[$0..<min($0 + Self.perRow, posts.count)]))
        }
    }

    var body: some View {
        ForEach(rows) { row in
            HStack(spacing: 2) {
                ForEach(row.posts) { post in
                    // A button, not a link: in a list a link draws a chevron beside every square.
                    Button { onOpen(post) } label: {
                        tile(post)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(post.title)
                    .accessibilityHint(post.media.isVideo ? "Opens the video post" : "Opens the picture post")
                }
                // Keeps the squares of a short last row the same size as the rest.
                ForEach(row.posts.count..<Self.perRow, id: \.self) { _ in
                    Color.clear.aspectRatio(1, contentMode: .fit)
                }
            }
            .padding(.bottom, 2)
        }
    }

    private func tile(_ post: Post) -> some View {
        let blurred = app.nsfw.blurs(post, in: .list)
        return Color(.secondarySystemBackground)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                RemoteImage(url: post.gridPicture, maxSize: 240) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    }
                }
                .blur(radius: blurred ? 24 : 0)
            }
            .clipped()
            .overlay(alignment: .topTrailing) {
                if post.media.isVideo {
                    Image(systemName: "play.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(6)
                        .shadow(radius: 2)
                }
            }
            .overlay {
                if blurred {
                    Text("NSFW")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.55), in: Capsule())
                }
            }
            .contentShape(Rectangle())
    }
}

private extension Post {
    /// The small picture for the grid: the thumbnail when there is one, else the picture.
    var gridPicture: URL? {
        if let thumbnailURL { return thumbnailURL }
        if case let .image(url) = media { return url }
        return nil
    }
}

private extension PostMedia {
    var isVideo: Bool {
        if case .video = self { return true }
        return false
    }
}
