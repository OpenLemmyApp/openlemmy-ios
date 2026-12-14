import Foundation
import Observation
import OpenLemmyKit

/// One scrolling list of posts with cursor paging.
@MainActor
@Observable
final class FeedModel {
    private(set) var posts: [Post] = []
    private(set) var isLoading = false
    private(set) var error: String?
    private(set) var reachedEnd = false
    var listing: ListingType
    var sort: PostSort = .hot
    /// Set for a single community's feed.
    let community: PostQuery.CommunityRef?
    /// Replaces the normal post listing, for example with a person's posts or saved posts.
    typealias Loader = @MainActor (any LemmyClient, String?) async throws -> Page<Post>
    private let loader: Loader?
    /// True for the home and community feeds, false for profiles and saved posts.
    var isNormalListing: Bool { loader == nil && community == nil }

    private var cursor: String?
    private var generation = 0

    init(listing: ListingType = .all, community: PostQuery.CommunityRef? = nil) {
        self.listing = listing
        self.community = community
        self.loader = nil
    }

    init(loader: @escaping Loader) {
        self.listing = .all
        self.community = nil
        self.loader = loader
    }

    func reload(using client: (any LemmyClient)?) async {
        generation += 1
        cursor = nil
        reachedEnd = false
        error = nil
        await loadPage(using: client, replacing: true)
    }

    func loadMoreIfNeeded(current post: Post, using client: (any LemmyClient)?) async {
        guard !isLoading, !reachedEnd,
              let index = posts.firstIndex(where: { $0.id == post.id }),
              index >= posts.count - 5 else { return }
        await loadPage(using: client, replacing: false)
    }

    private func loadPage(using client: (any LemmyClient)?, replacing: Bool) async {
        guard let client else { return }
        let started = generation
        isLoading = true
        defer { if started == generation { isLoading = false } }
        do {
            var page = try await fetch(using: client)
            // Lemmy still lists posts you deleted, to you alone, so you could restore them.
            // They are gone for everyone else, so leave them out here too.
            var visible = page.items.filter { !$0.isDeleted }
            // A page of nothing but deleted posts would leave nothing to scroll to, and
            // so nothing to ask for the next page. Fetch on, a few pages at most.
            var extraPages = 0
            while visible.isEmpty, !page.items.isEmpty, let next = page.nextCursor, extraPages < 3 {
                guard started == generation else { return }
                cursor = next
                page = try await fetch(using: client)
                visible = page.items.filter { !$0.isDeleted }
                extraPages += 1
            }
            guard started == generation else { return }
            if replacing {
                posts = visible
            } else {
                let known = Set(posts.map(\.id))
                posts.append(contentsOf: visible.filter { !known.contains($0.id) })
            }
            cursor = page.nextCursor
            reachedEnd = page.nextCursor == nil || page.items.isEmpty
        } catch {
            guard started == generation else { return }
            self.error = error.localizedDescription
        }
    }

    private func fetch(using client: any LemmyClient) async throws -> Page<Post> {
        if let loader {
            try await loader(client, cursor)
        } else {
            try await client.posts(PostQuery(listing: listing, sort: sort, community: community, cursor: cursor))
        }
    }

    // MARK: Actions with optimistic updates

    func vote(_ post: Post, _ tapped: Vote, using client: (any LemmyClient)?) async {
        guard let client, client.isAuthenticated else {
            error = LemmyError.notLoggedIn.localizedDescription
            return
        }
        let newVote = post.myVote.toggled(tapped)
        replace(post.applyingVote(newVote))
        do {
            replace(try await client.vote(postID: post.id, newVote))
        } catch {
            replace(post)
            self.error = error.localizedDescription
        }
    }

    func toggleSave(_ post: Post, using client: (any LemmyClient)?) async {
        guard let client, client.isAuthenticated else {
            error = LemmyError.notLoggedIn.localizedDescription
            return
        }
        var optimistic = post
        optimistic.isSaved.toggle()
        replace(optimistic)
        do {
            replace(try await client.save(postID: post.id, optimistic.isSaved))
        } catch {
            replace(post)
            self.error = error.localizedDescription
        }
    }

    /// Applies a change made elsewhere. A post its author deleted leaves the list.
    func replace(_ post: Post) {
        guard let index = posts.firstIndex(where: { $0.id == post.id }) else { return }
        if post.isDeleted {
            posts.remove(at: index)
        } else {
            posts[index] = post
        }
    }

    func clearError() { error = nil }
}
