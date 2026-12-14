import SwiftUI
import OpenLemmyKit

/// Search posts, communities and people across everything the instance knows about.
struct SearchView: View {
    enum Scope: Hashable {
        case posts, communities, people
    }

    /// When set, only this community's posts are searched.
    var community: Community? = nil

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var scope: Scope = .posts
    @FocusState private var fieldFocused: Bool
    @State private var posts: [Post] = []
    @State private var communities: [Community] = []
    @State private var people: [Person] = []
    @State private var isSearching = false
    @State private var error: String?
    /// What the shown results belong to, so stale results are never shown for a new query.
    @State private var searched: SearchKey?

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        List {
            if term.count < 2, let community {
                ContentUnavailableView(
                    "Search c/\(community.name)",
                    systemImage: "magnifyingglass",
                    description: Text("Find posts in this community.")
                )
                .listRowSeparator(.hidden)
            } else if term.count < 2 {
                ContentUnavailableView(
                    "Search Lemmy",
                    systemImage: "magnifyingglass",
                    // Verbatim: the example address would otherwise turn into an email link.
                    description: Text(verbatim: "Find posts, communities and people from across the fediverse. For someone on another instance, type their full address, like name@lemmy.world.")
                )
                .listRowSeparator(.hidden)
            } else if isSearching {
                HStack { Spacer(); ProgressView(); Spacer() }
                    .listRowSeparator(.hidden)
            } else if let error {
                Text(error).foregroundStyle(.secondary)
            } else if searched == SearchKey(term: term, scope: scope) {
                switch scope {
                case .posts:
                    if posts.isEmpty { noResults }
                    ForEach(posts) { post in
                        NavigationLink(value: HomeRoute.post(post)) { SearchPostRow(post: post) }
                    }
                case .communities:
                    if communities.isEmpty { noResults }
                    ForEach(communities) { community in
                        NavigationLink(value: HomeRoute.community(community)) { CommunityRow(community: community) }
                    }
                case .people:
                    if people.isEmpty { noResults }
                    ForEach(people) { person in
                        NavigationLink(value: HomeRoute.person(person)) { SearchPersonRow(person: person) }
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Search")
        // Drawn by hand, like Home and profiles. The system search field lives in the
        // navigation bar, and that bar then stayed on screen over the profiles opened from
        // here, which draw their own back button: two back buttons.
        .toolbar(.hidden, for: .navigationBar)
        .topBar { header }
        .onAppear { if query.isEmpty { fieldFocused = true } }
        .task(id: SearchKey(term: term, scope: scope)) { await search() }
    }

    private var header: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                GlassIconButton("Back", systemImage: "chevron.left", size: HomeView.buttonSize) { dismiss() }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                    TextField(community.map { "Search c/\($0.name)" } ?? String(localized: "Search Lemmy"), text: $query)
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
            if community == nil {
                Picker("Search in", selection: $scope) {
                    Text("Posts").tag(Scope.posts)
                    Text("Communities").tag(Scope.communities)
                    Text("People").tag(Scope.people)
                }
                .pickerStyle(.segmented)
            }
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
        let scope: Scope
    }

    private func search() async {
        let term = term
        let scope = scope
        guard term.count >= 2, let client = app.client else { return }
        // Wait for typing to pause so every keystroke does not hit the server.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        isSearching = true
        error = nil
        defer { isSearching = false }
        do {
            switch scope {
            case .posts:
                if let community {
                    posts = try await client.searchPosts(term, communityID: community.id, limit: 30)
                } else {
                    posts = try await client.searchPosts(term, limit: 30)
                }
            case .communities: communities = try await client.searchCommunities(term, limit: 30)
            case .people: people = try await client.searchPeople(term, limit: 30)
            }
            guard !Task.isCancelled else { return }
            searched = SearchKey(term: term, scope: scope)
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }
}

/// A compact post row for search results.
struct SearchPostRow: View {
    let post: Post

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                AvatarView(url: post.community.iconURL, name: post.community.name, size: 18)
                Text("c/\(post.community.name)").font(.caption.weight(.semibold))
                Text("· \(post.published.shortAge)").font(.caption).foregroundStyle(.secondary)
            }
            Text(post.title).font(.subheadline.weight(.medium)).lineLimit(3)
            HStack(spacing: 12) {
                Label(post.score.compact, systemImage: "arrowshape.up")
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
            AvatarView(url: person.avatarURL, name: person.name, size: 36)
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
