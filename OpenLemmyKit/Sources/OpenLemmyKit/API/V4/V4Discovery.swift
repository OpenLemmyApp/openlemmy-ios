import Foundation

// Reading and discovery on Lemmy API v4: search, links, history, directories, modlog,
// custom emojis, multi-communities and post tags.

extension V4 {
    struct Tag: Decodable {
        let id: Int
        let name: String
        let display_name: String?
        let summary: String?
        let color: String?
        let deleted: Bool?

        var model: PostTag {
            .init(id: id, name: name, displayName: display_name, summary: summary, color: color)
        }
    }

    struct Instance: Decodable {
        let id: Int
        let domain: String
        let published_at: Date?
        let software: String?
        let version: String?
    }

    struct FederatedInstanceView: Decodable {
        struct Site: Decodable {
            let name: String?
            let icon: String?
        }
        let instance: Instance
        let site: Site?

        var model: KnownInstance {
            .init(
                id: instance.id, domain: instance.domain, software: instance.software,
                version: instance.version, firstSeen: instance.published_at,
                name: site?.name, iconURL: site?.icon.nonEmptyURL
            )
        }
    }

    struct ModlogItem: Decodable {
        struct Entry: Decodable {
            let id: Int
            let kind: String
            let is_revert: Bool?
            let reason: String?
            let expires_at: Date?
            let published_at: Date
        }
        struct PostRef: Decodable {
            let id: Int
            let name: String
        }
        struct CommentRef: Decodable {
            let id: Int
            let content: String?
        }
        let modlog: Entry
        let moderator: Person?
        let target_person: Person?
        let target_instance: Instance?
        let target_community: Community?
        let target_post: PostRef?
        let target_comment: CommentRef?

        var model: ModlogEntry {
            .init(
                id: "v4-\(modlog.id)", action: ModlogAction(v4: modlog.kind),
                isRevert: modlog.is_revert ?? false, reason: modlog.reason,
                published: modlog.published_at, expires: modlog.expires_at,
                moderator: moderator?.model, person: target_person?.model,
                community: target_community?.model, postID: target_post?.id,
                postTitle: target_post?.name, commentID: target_comment?.id,
                commentText: target_comment?.content, instanceDomain: target_instance?.domain
            )
        }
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
    struct CustomEmojisResponse: Decodable { let custom_emojis: [CustomEmojiView] }

    struct MultiCommunityView: Decodable {
        struct Multi: Decodable {
            let id: Int
            let name: String
            let title: String?
            let summary: String?
            let sidebar: String?
            let ap_id: String?
            let local: Bool?
            let subscribers: Int?
            let communities: Int?
        }
        let multi: Multi
        let owner: Person?
        let follow_state: String?

        var model: MultiCommunity {
            .init(
                id: multi.id, name: multi.name, title: multi.title.nilIfBlank ?? multi.name,
                summary: multi.summary.nilIfBlank, sidebar: multi.sidebar.nilIfBlank,
                apID: multi.ap_id.nonEmptyURL, owner: owner?.model, isLocal: multi.local ?? false,
                subscribers: multi.subscribers ?? 0, communityCount: multi.communities ?? 0,
                subscription: SubscriptionState(v4: CommunityActions(
                    followed_at: nil, follow_state: follow_state, blocked_at: nil, received_ban_at: nil, notifications: nil
                )) ?? .notSubscribed
            )
        }
    }
    struct MultiCommunityDetailsResponse: Decodable {
        let multi_community_view: MultiCommunityView
        let communities: [CommunityView]
    }

    /// What `resolve_object` (and `search` for an address) found: one of several views,
    /// told apart by `type_`, with the view's fields beside it.
    struct ResolvedView: Decodable {
        let object: ResolvedObject?

        private enum CodingKeys: String, CodingKey { case type_ }

        init(from decoder: Decoder) throws {
            let type = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(String.self, forKey: .type_)
            switch type {
            case "post": object = .post(try PostView(from: decoder).model)
            case "comment": object = .comment(try CommentView(from: decoder).model)
            case "person":
                let view = try PersonDetailsResponse.PersonView(from: decoder)
                var person = view.person.model
                person.isAdmin = view.is_admin ?? false
                object = .person(person)
            case "community": object = .community(try CommunityView(from: decoder).community.model)
            case "multi_community": object = .multiCommunity(try MultiCommunityView(from: decoder).model)
            default: object = nil
            }
        }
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

    struct HidePostBody: Encodable { let post_id: Int; let hide: Bool }
    struct MarkPostReadBody: Encodable { let post_id: Int; let read: Bool }
    struct MarkPostsReadBody: Encodable { let post_ids: [Int]; let read: Bool }
    struct FollowMultiBody: Encodable { let multi_community_id: Int; let follow: Bool }
}

extension LemmyV4Client {
    public func search(_ query: SearchQuery) async throws -> SearchResults {
        var items: [URLQueryItem] = []
        items.add("search_term", query.term)
        switch query.kind {
        case .all: items.add("type_", "all")
        case .posts: items.add("type_", "posts")
        case .comments: items.add("type_", "comments")
        case .communities: items.add("type_", "communities")
        case .people: items.add("type_", "users")
        case .links, .media:
            items.add("type_", "posts")
            items.add("post_url_only", true)
        }
        items.add("listing_type", query.listing.v4)
        items.add("community_id", query.communityID)
        items.add("creator_id", query.creatorID)
        items.add("page_cursor", query.cursor)
        items.add("limit", query.limit)
        let response: V4.SearchResponse = try await http.get("search", query: items)
        // The server looks up links in the term, but not `!name@host` or `@name@host`.
        var resolved = response.resolve?.object
        if resolved == nil, query.cursor == nil, let address = LemmyLink.lookupAddress(in: query.term),
           address != query.term.trimmingCharacters(in: .whitespacesAndNewlines) {
            resolved = try? await resolve(address)
        }
        let results = SearchResults(
            resolved: resolved,
            posts: (response.posts ?? []).map(\.model),
            comments: (response.comments ?? []).map(\.model),
            communities: (response.communities ?? []).map(\.community.model),
            people: (response.persons ?? []).map(\.person.model),
            nextCursor: nil
        )
        // The cursor covers each kind separately ("none" once a kind is used up); stop when
        // a page brings nothing.
        let next = response.next_page.flatMap { cursor in
            cursor.split(separator: ",").allSatisfy { $0 == "none" } ? nil : cursor
        }
        var paged = results
        paged.nextCursor = results.count == 0 ? nil : next
        // The server has no such filter: the page is cut down here, after paging was worked out.
        if query.kind == .media { paged.posts = paged.posts.filter(\.isPictureOrVideo) }
        return paged
    }

    public func resolve(_ address: String) async throws -> ResolvedObject {
        let response: V4.ResolvedView = try await http.get(
            "resolve_object", query: [URLQueryItem(name: "q", value: address)])
        guard let object = response.object else { throw LemmyError.server(code: "couldnt_find_object", message: nil, status: 404) }
        return object
    }

    public func comment(id: Int) async throws -> Comment {
        let response: V4.CommentResponse = try await http.get("comment", query: [URLQueryItem(name: "id", value: "\(id)")])
        return response.comment_view.model
    }

    public func randomCommunity(showNSFW: Bool) async throws -> Community {
        var items: [URLQueryItem] = []
        items.add("type_", "all")
        items.add("show_nsfw", showNSFW)
        let response: V4.CommunityResponse = try await http.get("community/random", query: items)
        return response.community_view.community.model
    }

    public func linkMetadata(for url: URL) async throws -> LinkMetadata {
        let response: V4.LinkMetadataResponse = try await http.get(
            "post/site_metadata", query: [URLQueryItem(name: "url", value: url.absoluteString)])
        return response.model
    }

    public func hide(postID: Int, _ hide: Bool) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(.post, "post/hide", body: V4.HidePostBody(post_id: postID, hide: hide))
    }

    public func markRead(postIDs: [Int], _ read: Bool) async throws {
        try requireSignIn()
        guard !postIDs.isEmpty else { return }
        if postIDs.count == 1 {
            let _: IgnoredResponse = try await http.send(
                .post, "post/mark_as_read", body: V4.MarkPostReadBody(post_id: postIDs[0], read: read))
        } else {
            let _: IgnoredResponse = try await http.send(
                .post, "post/mark_as_read/many", body: V4.MarkPostsReadBody(post_ids: postIDs, read: read))
        }
    }

    private func accountPosts(_ path: String, extra: [URLQueryItem] = [], cursor: String?) async throws -> Page<Post> {
        try requireSignIn()
        var items = extra
        items.add("page_cursor", cursor)
        items.add("limit", PageNumber.size)
        let response: V4.Paged<V4.PostView> = try await http.get(path, query: items)
        return Page(items: response.items.map(\.model), nextCursor: response.items.isEmpty ? nil : response.next_page)
    }

    public func hiddenPosts(cursor: String?) async throws -> Page<Post> {
        try await accountPosts("account/hidden", cursor: cursor)
    }

    public func readPosts(cursor: String?) async throws -> Page<Post> {
        try await accountPosts("account/read", cursor: cursor)
    }

    private func likeItems(_ filter: VoteFilter, type: String) -> [URLQueryItem] {
        var items: [URLQueryItem] = []
        items.add("type_", type)
        items.add("like_type", filter == .upvoted ? "liked_only" : "disliked_only")
        return items
    }

    public func votedPosts(_ filter: VoteFilter, cursor: String?) async throws -> Page<Post> {
        try await accountPosts("account/liked", extra: likeItems(filter, type: "posts"), cursor: cursor)
    }

    public func votedComments(_ filter: VoteFilter, cursor: String?) async throws -> Page<Comment> {
        try requireSignIn()
        var items = likeItems(filter, type: "comments")
        items.add("page_cursor", cursor)
        items.add("limit", PageNumber.size)
        let response: V4.Paged<V4.CommentView> = try await http.get("account/liked", query: items)
        return Page(items: response.items.map(\.model), nextCursor: response.items.isEmpty ? nil : response.next_page)
    }

    public func people(_ query: PeopleQuery) async throws -> Page<PersonSummary> {
        var items: [URLQueryItem] = []
        items.add("type_", query.listing == .local ? "local" : "all")
        items.add("sort", query.sort.v4)
        items.add("search_term", query.term.nilIfBlank)
        items.add("page_cursor", query.cursor)
        items.add("limit", query.limit)
        let response: V4.Paged<V4.PersonDetailsResponse.PersonView> = try await http.get("person/list", query: items)
        let people = response.items.map { view in
            var person = view.person.model
            person.isAdmin = view.is_admin ?? false
            return PersonSummary(
                person: person, postCount: view.person.post_count ?? 0,
                commentCount: view.person.comment_count ?? 0, joined: view.person.published_at,
                isBanned: view.banned ?? false
            )
        }
        return Page(items: people, nextCursor: people.isEmpty ? nil : response.next_page)
    }

    public func knownInstances(_ kind: FederationKind, domain: String?, cursor: String?) async throws -> Page<KnownInstance> {
        var items: [URLQueryItem] = []
        items.add("kind", kind.rawValue)
        items.add("domain_filter", domain.nilIfBlank)
        items.add("page_cursor", cursor)
        items.add("limit", 50)
        let response: V4.Paged<V4.FederatedInstanceView> = try await http.get("federated_instances", query: items)
        return Page(items: response.items.map(\.model), nextCursor: response.items.isEmpty ? nil : response.next_page)
    }

    public func modlog(_ query: ModlogQuery) async throws -> Page<ModlogEntry> {
        var items: [URLQueryItem] = []
        items.add("type_", query.filter.v4)
        items.add("community_id", query.communityID)
        items.add("page_cursor", query.cursor)
        items.add("limit", query.limit)
        let response: V4.Paged<V4.ModlogItem> = try await http.get("modlog", query: items)
        return Page(items: response.items.map(\.model), nextCursor: response.items.isEmpty ? nil : response.next_page)
    }

    public func customEmojis() async throws -> [CustomEmoji] {
        let response: V4.CustomEmojisResponse = try await http.get("custom_emoji/list")
        return response.custom_emojis.compactMap(\.model)
    }

    public func multiCommunities(_ query: MultiCommunityQuery) async throws -> Page<MultiCommunity> {
        var items: [URLQueryItem] = []
        items.add("type_", query.listing.v4)
        items.add("sort", query.sort.v4)
        items.add("search_term", query.term.nilIfBlank)
        items.add("page_cursor", query.cursor)
        items.add("limit", query.limit)
        let response: V4.Paged<V4.MultiCommunityView> = try await http.get("multi_community/list", query: items)
        return Page(items: response.items.map(\.model), nextCursor: response.items.isEmpty ? nil : response.next_page)
    }

    public func multiCommunity(id: Int) async throws -> MultiCommunityDetails {
        let response: V4.MultiCommunityDetailsResponse = try await http.get(
            "multi_community", query: [URLQueryItem(name: "id", value: "\(id)")])
        return .init(multi: response.multi_community_view.model, communities: response.communities.map(\.community.model))
    }

    public func follow(multiCommunityID: Int, _ follow: Bool) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(
            .post, "multi_community/follow", body: V4.FollowMultiBody(multi_community_id: multiCommunityID, follow: follow))
    }

    func requireSignIn() throws {
        if !isAuthenticated { throw LemmyError.notLoggedIn }
    }
}
