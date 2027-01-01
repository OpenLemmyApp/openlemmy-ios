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
    /// Read posts were left out of what is shown, so an empty feed may not be empty.
    private(set) var leftOutRead = false
    var listing: ListingType
    var sort: PostSort = AppPrefs.postSort
    /// Set for a single community's feed.
    let community: PostQuery.CommunityRef?
    /// Set for a multi-community's feed.
    let multiCommunityID: Int?
    /// Only posts with this tag, in a community's feed.
    var tagID: Int?
    /// Replaces the normal post listing, for example with a person's posts or saved posts.
    typealias Loader = @MainActor (any LemmyClient, String?) async throws -> Page<Post>
    private let loader: Loader?
    /// For a loader that makes a feed of its own (News): the feed rules apply as if it
    /// were one shown here, instead of showing everything like a saved-posts list.
    private let feedPlace: FeedPlace?
    /// True for the home and community feeds, false for profiles and saved posts.
    var isNormalListing: Bool { loader == nil && community == nil }
    /// Where these posts are shown, for the NSFW rules.
    var place: FeedPlace {
        if let feedPlace { return feedPlace }
        if loader != nil { return .list }
        return community == nil && multiCommunityID == nil ? .frontPage : .chosen
    }

    private var cursor: String?
    private var generation = 0

    init(listing: ListingType = .all, community: PostQuery.CommunityRef? = nil, multiCommunityID: Int? = nil) {
        self.listing = listing
        self.community = community
        self.multiCommunityID = multiCommunityID
        self.loader = nil
        self.feedPlace = nil
    }

    init(loader: @escaping Loader, filteredAs feedPlace: FeedPlace? = nil) {
        self.listing = .all
        self.community = nil
        self.multiCommunityID = nil
        self.loader = loader
        self.feedPlace = feedPlace
    }

    /// A list that already has its first posts, such as search results, and goes on from
    /// `cursor` with `loader`.
    convenience init(seed: [Post], cursor: String?, loader: @escaping Loader) {
        self.init(loader: loader)
        posts = seed
        self.cursor = cursor
        reachedEnd = cursor == nil
    }

    /// The setting that leaves read posts out of feeds.
    static let hideReadKey = "feed.hideRead"

    /// The NSFW rules in force, set by `AppModel` for the active account.
    static var nsfwPolicySource: @MainActor () -> NSFWPolicy = { .signedOut }

    /// Feeds leave out deleted and hidden posts, read ones when the setting says so, and
    /// NSFW posts the NSFW settings leave out. Lists such as saved posts or your history
    /// show everything they are given, except NSFW when the account doesn't show it.
    private func shows(_ post: Post, policy: NSFWPolicy) -> Bool {
        if post.isDeleted || policy.hides(post) { return false }
        guard loader == nil || feedPlace != nil else { return true }
        if post.isHidden { return false }
        if post.isRead, UserDefaults.standard.bool(forKey: Self.hideReadKey) { return false }
        return policy.allows(post, in: place)
    }

    private func leftOutForBeingRead(_ post: Post) -> Bool {
        loader == nil && post.isRead && !post.isDeleted && !post.isHidden
            && UserDefaults.standard.bool(forKey: Self.hideReadKey)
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
        // Asked by a row as it appears. Scrolling fast, the row is gone again before the
        // page arrives, and its task is cancelled: the page is loaded apart from it, so it
        // still arrives and the next one can be asked for.
        await Task { await loadPage(using: client, replacing: false) }.value
    }

    private func loadPage(using client: (any LemmyClient)?, replacing: Bool) async {
        guard let client else { return }
        let started = generation
        isLoading = true
        defer { if started == generation { isLoading = false } }
        do {
            var page = try await fetch(using: client)
            // Lemmy still lists posts you deleted, to you alone, so you could restore them.
            // They are gone for everyone else, so leave them out here too. Read posts go
            // when the setting asks for it.
            let policy = Self.nsfwPolicySource()
            var visible = page.items.filter { shows($0, policy: policy) }
            var sawRead = page.items.contains(where: leftOutForBeingRead)
            // A page of nothing but left-out posts would leave nothing to scroll to, and
            // so nothing to ask for the next page. Fetch on, a few pages at most.
            var extraPages = 0
            while visible.count < 3, !page.items.isEmpty, let next = page.nextCursor, extraPages < 4 {
                guard started == generation else { return }
                cursor = next
                page = try await fetch(using: client)
                visible += page.items.filter { shows($0, policy: policy) }
                sawRead = sawRead || page.items.contains(where: leftOutForBeingRead)
                extraPages += 1
            }
            guard started == generation else { return }
            if replacing {
                posts = visible
                leftOutRead = sawRead
            } else {
                leftOutRead = leftOutRead || sawRead
                let known = Set(posts.map(\.id))
                posts.append(contentsOf: visible.filter { !known.contains($0.id) })
            }
            cursor = page.nextCursor
            reachedEnd = page.nextCursor == nil || page.items.isEmpty
        } catch {
            guard started == generation else { return }
            self.error = error.shownMessage
        }
    }

    private func fetch(using client: any LemmyClient) async throws -> Page<Post> {
        if let loader {
            try await loader(client, cursor)
        } else {
            try await client.posts(PostQuery(
                listing: listing, sort: sort, community: community,
                multiCommunityID: multiCommunityID, tagID: tagID, cursor: cursor
            ))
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
            self.error = error.shownMessage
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
            self.error = error.shownMessage
        }
    }

    /// Hides the post on the account; it leaves the list at once.
    func hide(_ post: Post, using client: (any LemmyClient)?) async {
        guard let client, client.isAuthenticated else {
            error = LemmyError.notLoggedIn.localizedDescription
            return
        }
        var hidden = post
        hidden.isHidden = true
        replace(hidden)
        do {
            try await client.hide(postID: post.id, true)
        } catch {
            if !posts.contains(where: { $0.id == post.id }) { posts.append(post) }
            self.error = error.shownMessage
        }
    }

    /// Applies a change made elsewhere. A post its author deleted, or you hid, leaves the
    /// list. A post you just read stays until the next refresh, so it does not vanish
    /// under your thumb.
    func replace(_ post: Post) {
        guard let index = posts.firstIndex(where: { $0.id == post.id }) else { return }
        if post.isDeleted || (post.isHidden && (loader == nil || feedPlace != nil)) {
            posts.remove(at: index)
        } else {
            posts[index] = post
        }
    }

    /// Marks or unmarks somebody as banned on the posts shown.
    func apply(_ ban: CommunityBan) {
        for index in posts.indices where posts[index].community.id == ban.communityID && posts[index].creator.id == ban.personID {
            posts[index].creator.isBannedFromCommunity = ban.isBanned
        }
    }

    func clearError() { error = nil }
}

/// A feed in a navigation route, compared by identity.
struct FeedRef: Hashable {
    let feed: FeedModel

    init(_ feed: FeedModel) { self.feed = feed }

    static func == (lhs: FeedRef, rhs: FeedRef) -> Bool { lhs.feed === rhs.feed }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(feed)) }
}
