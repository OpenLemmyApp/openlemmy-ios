import SwiftUI
import OpenLemmyKit

/// Search posts and communities across everything the instance knows about.
struct SearchView: View {
    enum Scope: Hashable {
        case posts, communities
    }

    @Environment(AppModel.self) private var app
    @State private var query = ""
    @State private var scope: Scope = .posts
    @State private var isPresented = false
    @State private var posts: [Post] = []
    @State private var communities: [Community] = []
    @State private var isSearching = false
    @State private var error: String?
    /// What the shown results belong to, so stale results are never shown for a new query.
    @State private var searched: SearchKey?

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        List {
            if term.count < 2 {
                ContentUnavailableView(
                    "Search Lemmy",
                    systemImage: "magnifyingglass",
                    description: Text("Find posts and communities from across the fediverse.")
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
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, isPresented: $isPresented, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Lemmy")
        .searchScopes($scope) {
            Text("Posts").tag(Scope.posts)
            Text("Communities").tag(Scope.communities)
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .onAppear { if query.isEmpty { isPresented = true } }
        .task(id: SearchKey(term: term, scope: scope)) { await search() }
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
            case .posts: posts = try await client.searchPosts(term, limit: 30)
            case .communities: communities = try await client.searchCommunities(term, limit: 30)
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
