import Foundation

// Reading and discovery on Lemmy API v3 (0.19). Several of these arrived only with 1.0;
// those throw `LemmyError.unsupported` here, and the app hides them on v3 instances.

extension V3 {
    struct ResolveResponse: Decodable {
        let comment: CommentView?
        let post: PostView?
        let community: CommunityView?
        let person: PersonDetailsResponse.PersonView?

        var object: ResolvedObject? {
            if let post { return .post(post.model) }
            if let comment { return .comment(comment.model) }
            if let community { return .community(community.community.model(subscribers: community.counts?.subscribers)) }
            if let person {
                var model = person.person.model
                model.isAdmin = person.is_admin ?? false
                return .person(model)
            }
            return nil
        }
    }

    struct FullSearchResponse: Decodable {
        let comments: [CommentView]?
        let posts: [PostView]?
        let communities: [CommunityView]?
        let users: [PersonDetailsResponse.PersonView]?
    }

    struct LinkMetadataResponse: Decodable {
        struct Metadata: Decodable {
            let content_type: String?
            let title: String?
            let description: String?
            let image: String?
            let embed_video_url: String?
        }
        let metadata: Metadata

        var model: LinkMetadata {
            .init(
                title: metadata.title.nilIfBlank, summary: metadata.description.nilIfBlank,
                imageURL: metadata.image.nonEmptyURL.flatMap { SafeLinks.isWebURL($0) ? $0 : nil },
                contentType: metadata.content_type.nilIfBlank,
                embedVideoURL: metadata.embed_video_url.nonEmptyURL
            )
        }
    }

    struct FederatedInstancesResponse: Decodable {
        struct Instance: Decodable {
            let id: Int
            let domain: String
            let published: Date?
            let software: String?
            let version: String?

            var model: KnownInstance {
                .init(id: id, domain: domain, software: software, version: version, firstSeen: published)
            }
        }
        struct Lists: Decodable {
            let linked: [Instance]?
            let allowed: [Instance]?
            let blocked: [Instance]?
        }
        let federated_instances: Lists?
    }

    struct CustomEmojiView: Decodable {
        struct Emoji: Decodable {
            let id: Int
            let shortcode: String
            let image_url: String
            let alt_text: String?
            let category: String?
        }
        struct Keyword: Decodable { let keyword: String }
        let custom_emoji: Emoji
        let keywords: [Keyword]?

        var model: CustomEmoji? {
            guard let url = custom_emoji.image_url.nonEmptyURL, SafeLinks.isWebURL(url) else { return nil }
            return .init(
                id: custom_emoji.id, shortcode: custom_emoji.shortcode, imageURL: url,
                altText: custom_emoji.alt_text.nilIfBlank ?? custom_emoji.shortcode,
                category: custom_emoji.category.nilIfBlank ?? "", keywords: (keywords ?? []).map(\.keyword)
            )
        }
    }
    struct CustomEmojisInSite: Decodable { let custom_emojis: [CustomEmojiView]? }

    /// v3 sends the modlog as one list per kind of action, each with its own fields.
    struct ModlogResponse: Decodable {
        let removed_posts: [ModlogRow]?
        let locked_posts: [ModlogRow]?
        let featured_posts: [ModlogRow]?
        let removed_comments: [ModlogRow]?
        let removed_communities: [ModlogRow]?
        let banned_from_community: [ModlogRow]?
        let banned: [ModlogRow]?
        let added_to_community: [ModlogRow]?
        let transferred_to_community: [ModlogRow]?
        let added: [ModlogRow]?
        let admin_purged_persons: [ModlogRow]?
        let admin_purged_communities: [ModlogRow]?
        let admin_purged_posts: [ModlogRow]?
        let admin_purged_comments: [ModlogRow]?
        let hidden_communities: [ModlogRow]?

        /// Every list's entries, newest first, and how many the longest list had.
        var entries: (items: [ModlogEntry], longest: Int) {
            let lists: [(ModlogAction, [ModlogRow]?)] = [
                (.removePost, removed_posts), (.lockPost, locked_posts), (.featurePost, featured_posts),
                (.removeComment, removed_comments), (.removeCommunity, removed_communities),
                (.banFromCommunity, banned_from_community), (.ban, banned),
                (.addModerator, added_to_community), (.transferCommunity, transferred_to_community),
                (.addAdmin, added), (.purgePerson, admin_purged_persons),
                (.purgeCommunity, admin_purged_communities), (.purgePost, admin_purged_posts),
                (.purgeComment, admin_purged_comments), (.hideCommunity, hidden_communities),
            ]
            let items = lists.flatMap { action, rows in (rows ?? []).compactMap { $0.entry(action) } }
            let longest = lists.map { $0.1?.count ?? 0 }.max() ?? 0
            return (items.sorted { $0.published > $1.published }, longest)
        }
    }

    struct ModlogRow: Decodable {
        /// The action object; its key differs per list (`mod_remove_post`, `mod_ban`, …).
        struct Action: Decodable {
            let id: Int
            let reason: String?
            let when_: Date
            let expires: Date?
            let removed: Bool?
            let locked: Bool?
            let featured: Bool?
            let banned: Bool?
            let hidden: Bool?
        }
        struct CommentRef: Decodable {
            let id: Int
            let content: String?
        }

        let action: Action?
        let moderator: Person?
        let admin: Person?
        let post: PostRef?
        let comment: CommentRef?
        let commenter: Person?
        let community: Community?
        let banned_person: Person?
        let modded_person: Person?

        private struct Key: CodingKey {
            var stringValue: String
            var intValue: Int? { nil }
            init(_ string: String) { stringValue = string }
            init?(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }

        private static let actionKeys = [
            "mod_remove_post", "mod_lock_post", "mod_feature_post", "mod_remove_comment",
            "mod_remove_community", "mod_ban_from_community", "mod_ban", "mod_add_community",
            "mod_transfer_community", "mod_add", "admin_purge_person", "admin_purge_community",
            "admin_purge_post", "admin_purge_comment", "mod_hide_community",
        ]

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            action = Self.actionKeys.lazy.compactMap { try? c.decodeIfPresent(Action.self, forKey: Key($0)) }.first
            moderator = try? c.decodeIfPresent(Person.self, forKey: Key("moderator"))
            admin = try? c.decodeIfPresent(Person.self, forKey: Key("admin"))
            post = try? c.decodeIfPresent(PostRef.self, forKey: Key("post"))
            comment = try? c.decodeIfPresent(CommentRef.self, forKey: Key("comment"))
            commenter = try? c.decodeIfPresent(Person.self, forKey: Key("commenter"))
            community = try? c.decodeIfPresent(Community.self, forKey: Key("community"))
            banned_person = try? c.decodeIfPresent(Person.self, forKey: Key("banned_person"))
            modded_person = try? c.decodeIfPresent(Person.self, forKey: Key("modded_person"))
        }

        func entry(_ kind: ModlogAction) -> ModlogEntry? {
            guard let action else { return nil }
            let isRevert: Bool = switch kind {
            // For moderators and admins, `removed` means they were taken off the team.
            case .addModerator, .addAdmin: action.removed == true
            case .removePost, .removeComment, .removeCommunity: action.removed == false
            case .lockPost: action.locked == false
            case .featurePost: action.featured == false
            case .ban, .banFromCommunity: action.banned == false
            case .hideCommunity: action.hidden == false
            default: false
            }
            return ModlogEntry(
                id: "v3-\(kind.rawValue)-\(action.id)", action: kind, isRevert: isRevert,
                reason: action.reason, published: action.when_, expires: action.expires,
                moderator: (moderator ?? admin)?.model,
                person: (banned_person ?? modded_person ?? commenter)?.model,
                community: community?.model(), postID: post?.id, postTitle: post?.name,
                commentID: comment?.id, commentText: comment?.content
            )
        }
    }

    struct HidePostsBody: Encodable { let post_ids: [Int]; let hide: Bool }
    struct MarkPostsReadBody: Encodable { let post_ids: [Int]; let read: Bool }
}

/// Lemmy 0.19 sends every instance it knows in one answer, several megabytes on large
/// instances. It is kept for a while so paging and filtering do not fetch it again.
actor FederatedInstancesCache {
    static let shared = FederatedInstancesCache()
    private var stored: [String: (fetched: Date, lists: V3.FederatedInstancesResponse.Lists)] = [:]

    func lists(for host: String, fetch: () async throws -> V3.FederatedInstancesResponse.Lists) async throws -> V3.FederatedInstancesResponse.Lists {
        if let entry = stored[host], entry.fetched.timeIntervalSinceNow > -600 { return entry.lists }
        let lists = try await fetch()
        stored[host] = (Date(), lists)
        return lists
    }

    /// After an admin changed the lists.
    func forget(_ host: String) { stored[host] = nil }
}

extension LemmyV3Client {
    public func search(_ query: SearchQuery) async throws -> SearchResults {
        let page = PageNumber.current(query.cursor)
        var items: [URLQueryItem] = []
        items.add("q", query.term)
        let type: String = switch query.kind {
        case .all: "All"
        case .posts: "Posts"
        case .comments: "Comments"
        case .communities: "Communities"
        case .people: "Users"
        case .links: "Url"
        case .media: "Posts"
        }
        items.add("type_", type)
        items.add("listing_type", query.listing.v3)
        items.add("community_id", query.communityID)
        items.add("creator_id", query.creatorID)
        items.add("sort", "TopAll")
        items.add("page", page)
        items.add("limit", query.limit)
        // v3 search does not look addresses up, and a text search for one is slow on big
        // instances (lemmy.world timed out after 50 s in December 2026). Look it up instead,
        // and search the text only when that finds nothing.
        if page == 1, let address = LemmyLink.lookupAddress(in: query.term),
           let resolved = try? await resolve(address) {
            return SearchResults(resolved: resolved)
        }
        let response: V3.FullSearchResponse = try await http.get("search", query: items)
        let results = SearchResults(
            posts: (response.posts ?? []).map(\.model),
            comments: (response.comments ?? []).map(\.model),
            communities: (response.communities ?? []).map { $0.community.model(subscribers: $0.counts?.subscribers) },
            people: (response.users ?? []).map(\.person.model)
        )
        // With "All" each kind gets its own page of `limit`; go on while any kind filled one.
        let fullest = [results.posts.count, results.comments.count, results.communities.count, results.people.count].max() ?? 0
        var paged = results
        paged.nextCursor = fullest >= query.limit ? String(page + 1) : nil
        // The server has no such filter: the page is cut down here, after paging was worked out.
        if query.kind == .media { paged.posts = paged.posts.filter(\.isPictureOrVideo) }
        return paged
    }

    public func resolve(_ address: String) async throws -> ResolvedObject {
        let response: V3.ResolveResponse = try await http.get(
            "resolve_object", query: [URLQueryItem(name: "q", value: address)])
        guard let object = response.object else { throw LemmyError.server(code: "couldnt_find_object", message: nil, status: 404) }
        return object
    }

    public func comment(id: Int) async throws -> Comment {
        let response: V3.CommentResponse = try await http.get("comment", query: [URLQueryItem(name: "id", value: "\(id)")])
        return response.comment_view.model
    }

    public func randomCommunity(showNSFW: Bool) async throws -> Community {
        // No random call before 1.0: pick from a random page of the busier communities.
        for page in [Int.random(in: 1...10), 1] {
            let found = try await communities(CommunityListQuery(
                listing: .all, sort: .active, showNSFW: showNSFW, cursor: String(page), limit: 20
            )).items
            if let pick = found.randomElement() { return pick.community }
        }
        throw LemmyError.server(code: "couldnt_find_community", message: nil, status: 404)
    }

    public func linkMetadata(for url: URL) async throws -> LinkMetadata {
        let response: V3.LinkMetadataResponse = try await http.get(
            "post/site_metadata", query: [URLQueryItem(name: "url", value: url.absoluteString)])
        return response.model
    }

    public func hide(postID: Int, _ hide: Bool) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(.post, "post/hide", body: V3.HidePostsBody(post_ids: [postID], hide: hide))
    }

    public func markRead(postIDs: [Int], _ read: Bool) async throws {
        try requireSignIn()
        guard !postIDs.isEmpty else { return }
        let _: IgnoredResponse = try await http.send(
            .post, "post/mark_as_read", body: V3.MarkPostsReadBody(post_ids: postIDs, read: read))
    }

    public func hiddenPosts(cursor: String?) async throws -> Page<Post> { throw LemmyError.unsupported }

    public func readPosts(cursor: String?) async throws -> Page<Post> { throw LemmyError.unsupported }

    public func votedPosts(_ filter: VoteFilter, cursor: String?) async throws -> Page<Post> {
        try requireSignIn()
        let page = PageNumber.current(cursor)
        var items: [URLQueryItem] = []
        items.add(filter == .upvoted ? "liked_only" : "disliked_only", true)
        items.add("type_", "All")
        items.add("sort", "New")
        items.add("page", page)
        items.add("limit", PageNumber.size)
        let response: V3.GetPostsResponse = try await http.get("post/list", query: items)
        let posts = response.posts.map(\.model)
        return Page(items: posts, nextCursor: PageNumber.next(after: page, received: posts.count))
    }

    public func votedComments(_ filter: VoteFilter, cursor: String?) async throws -> Page<Comment> {
        try requireSignIn()
        let page = PageNumber.current(cursor)
        var items: [URLQueryItem] = []
        items.add(filter == .upvoted ? "liked_only" : "disliked_only", true)
        items.add("type_", "All")
        items.add("sort", "New")
        items.add("page", page)
        items.add("limit", PageNumber.size)
        let response: V3.GetCommentsResponse = try await http.get("comment/list", query: items)
        let comments = response.comments.map(\.model)
        return Page(items: comments, nextCursor: PageNumber.next(after: page, received: comments.count))
    }

    public func people(_ query: PeopleQuery) async throws -> Page<PersonSummary> { throw LemmyError.unsupported }

    public func knownInstances(_ kind: FederationKind, domain: String?, cursor: String?) async throws -> Page<KnownInstance> {
        let lists = try await FederatedInstancesCache.shared.lists(for: host) {
            let response: V3.FederatedInstancesResponse = try await http.get("federated_instances")
            guard let lists = response.federated_instances else { throw LemmyError.decoding("No instance list") }
            return lists
        }
        let all: [V3.FederatedInstancesResponse.Instance] = switch kind {
        case .linked: lists.linked ?? []
        case .allowed: lists.allowed ?? []
        case .blocked: lists.blocked ?? []
        }
        let filter = domain.nilIfBlank?.lowercased()
        let matching = filter.map { term in all.filter { $0.domain.lowercased().contains(term) } } ?? all
        let start = cursor.flatMap(Int.init) ?? 0
        let size = 50
        guard start < matching.count else { return Page(items: [], nextCursor: nil) }
        let end = min(start + size, matching.count)
        return Page(items: matching[start..<end].map(\.model), nextCursor: end < matching.count ? String(end) : nil)
    }

    public func modlog(_ query: ModlogQuery) async throws -> Page<ModlogEntry> {
        let page = PageNumber.current(query.cursor)
        var items: [URLQueryItem] = []
        items.add("type_", query.filter.v3)
        items.add("community_id", query.communityID)
        items.add("page", page)
        items.add("limit", query.limit)
        let response: V3.ModlogResponse = try await http.get("modlog", query: items)
        let (entries, longest) = response.entries
        return Page(items: entries, nextCursor: longest >= query.limit ? String(page + 1) : nil)
    }

    public func customEmojis() async throws -> [CustomEmoji] {
        let site: V3.CustomEmojisInSite = try await http.get("site")
        return (site.custom_emojis ?? []).compactMap(\.model)
    }

    public func multiCommunities(_ query: MultiCommunityQuery) async throws -> Page<MultiCommunity> { throw LemmyError.unsupported }

    public func multiCommunity(id: Int) async throws -> MultiCommunityDetails { throw LemmyError.unsupported }

    public func follow(multiCommunityID: Int, _ follow: Bool) async throws { throw LemmyError.unsupported }

    func requireSignIn() throws {
        if !isAuthenticated { throw LemmyError.notLoggedIn }
    }
}
