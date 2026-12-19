import Foundation

/// Talks to instances on Lemmy 1.0 and later through `/api/v4`.
public struct LemmyV4Client: LemmyClient {
    public let host: String
    public let apiVersion: APIVersion = .v4
    let http: HTTPClient
    private let session: URLSession

    public init(host: String, token: String? = nil, session: URLSession) {
        self.host = host
        self.session = session
        self.http = HTTPClient(
            apiBase: OnionAddress.baseURL(host: host)!.appending(path: "api/v4"),
            token: token,
            session: session
        )
    }

    public var isAuthenticated: Bool { http.token != nil }

    public func authenticated(with token: String?) -> LemmyV4Client {
        LemmyV4Client(host: host, token: token, session: session)
    }

    // MARK: Instance and account

    public func instanceInfo() async throws -> InstanceInfo {
        let site: V4.GetSiteResponse = try await http.get("site")
        return site.model(host: host)
    }

    public func myUser() async throws -> MyUser? {
        guard isAuthenticated else { return nil }
        let info: V4.MyUserInfo = try await http.get("account")
        return info.model
    }

    public func login(username: String, password: String, totp: String?) async throws -> LoginResult {
        let body = V4.LoginBody(
            username_or_email: username, password: password,
            totp_2fa_token: totp.nilIfBlank, stay_logged_in: true
        )
        let response: V4.LoginResponse = try await http.send(.post, "account/auth/login", body: body)
        return LoginResult(
            token: response.jwt,
            registrationCreated: response.registration_created ?? false,
            verifyEmailSent: response.verify_email_sent ?? false
        )
    }

    public func logout() async throws {
        let _: IgnoredResponse = try await http.send(.post, "account/auth/logout", body: V4.EmptyBody())
    }

    public func deleteAccount(password: String, deleteContent: Bool) async throws {
        try requireAuth()
        let body = V4.DeleteAccountBody(password: password, delete_content: deleteContent)
        let _: IgnoredResponse = try await http.send(.delete, "account", body: body)
    }

    // MARK: Reading

    public func posts(_ query: PostQuery) async throws -> Page<Post> {
        let (sort, timeRange) = query.sort.v4
        var items: [URLQueryItem] = []
        items.add("type_", query.listing.v4)
        items.add("sort", sort)
        items.add("time_range_seconds", timeRange)
        items.add("limit", query.limit)
        items.add("page_cursor", query.cursor)
        switch query.community {
        case let .id(id): items.add("community_id", id)
        case let .name(name): items.add("community_name", name)
        case nil: break
        }
        items.add("multi_community_id", query.multiCommunityID)
        items.add("tag_id", query.tagID)
        let response: V4.Paged<V4.PostView> = try await http.get("post/list", query: items)
        return Page(items: response.items.map(\.model), nextCursor: response.next_page)
    }

    public func post(id: Int) async throws -> Post {
        let response: V4.PostResponse = try await http.get("post", query: [URLQueryItem(name: "id", value: "\(id)")])
        return response.post_view.model
    }

    public func comments(_ query: CommentQuery) async throws -> [Comment] {
        var items: [URLQueryItem] = []
        items.add("post_id", query.postID)
        items.add("parent_id", query.parentID)
        items.add("sort", query.sort.v4)
        items.add("max_depth", query.maxDepth)
        items.add("limit", query.limit)
        let response: V4.Paged<V4.CommentView> = try await http.get("comment/list", query: items)
        return response.items.map(\.model)
    }

    // MARK: Interaction

    public func vote(postID: Int, _ vote: Vote) async throws -> Post {
        try requireAuth()
        let response: V4.PostResponse = try await http.send(
            .post, "post/like", body: V4.PostLikeBody(post_id: postID, is_upvote: vote.isUpvote))
        return response.post_view.model
    }

    public func vote(commentID: Int, _ vote: Vote) async throws -> Comment {
        try requireAuth()
        let response: V4.CommentResponse = try await http.send(
            .post, "comment/like", body: V4.CommentLikeBody(comment_id: commentID, is_upvote: vote.isUpvote))
        return response.comment_view.model
    }

    public func save(postID: Int, _ save: Bool) async throws -> Post {
        try requireAuth()
        let response: V4.PostResponse = try await http.send(
            .put, "post/save", body: V4.SavePostBody(post_id: postID, save: save))
        return response.post_view.model
    }

    public func save(commentID: Int, _ save: Bool) async throws -> Comment {
        try requireAuth()
        let response: V4.CommentResponse = try await http.send(
            .put, "comment/save", body: V4.SaveCommentBody(comment_id: commentID, save: save))
        return response.comment_view.model
    }

    public func createComment(postID: Int, parentID: Int?, content: String) async throws -> Comment {
        try requireAuth()
        let response: V4.CommentResponse = try await http.send(
            .post, "comment", body: V4.CreateCommentBody(content: content, post_id: postID, parent_id: parentID))
        return response.comment_view.model
    }

    public func follow(communityID: Int, _ follow: Bool) async throws {
        try requireAuth()
        let _: IgnoredResponse = try await http.send(
            .post, "community/follow", body: V4.FollowBody(community_id: communityID, follow: follow))
    }

    // MARK: Writing

    public func createPost(_ draft: PostDraft) async throws -> Post {
        try requireAuth()
        let body = V4.CreatePostBody(
            name: draft.title.trimmingCharacters(in: .whitespacesAndNewlines), community_id: draft.communityID,
            url: draft.url?.absoluteString, body: draft.body.nilIfBlank, nsfw: draft.isNSFW,
            alt_text: draft.altText.nilIfBlank, tags: draft.tagIDs.flatMap { $0.isEmpty ? nil : $0 }
        )
        let response: V4.PostResponse = try await http.send(.post, "post", body: body)
        return response.post_view.model
    }

    public func editPost(id: Int, _ draft: PostDraft) async throws -> Post {
        try requireAuth()
        // When editing, a missing field means "keep it", so cleared fields are sent as ""
        // which Lemmy reads as "remove it".
        let body = V4.EditPostBody(
            post_id: id, name: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
            url: draft.url?.absoluteString ?? "", body: draft.body.nilIfBlank ?? "", nsfw: draft.isNSFW,
            alt_text: draft.altText.nilIfBlank ?? "", tags: draft.tagIDs
        )
        let response: V4.PostResponse = try await http.send(.put, "post", body: body)
        return response.post_view.model
    }

    public func deletePost(id: Int, _ deleted: Bool) async throws -> Post {
        try requireAuth()
        let response: V4.PostResponse = try await http.send(
            .delete, "post", body: V4.DeletePostBody(post_id: id, deleted: deleted))
        return response.post_view.model
    }

    public func editComment(id: Int, content: String) async throws -> Comment {
        try requireAuth()
        let response: V4.CommentResponse = try await http.send(
            .put, "comment", body: V4.EditCommentBody(comment_id: id, content: content))
        return response.comment_view.model
    }

    public func deleteComment(id: Int, _ deleted: Bool) async throws -> Comment {
        try requireAuth()
        let response: V4.CommentResponse = try await http.send(
            .delete, "comment", body: V4.DeleteCommentBody(comment_id: id, deleted: deleted))
        return response.comment_view.model
    }

    public func uploadImage(_ data: Data, filename: String, mimeType: String) async throws -> UploadedImage {
        try requireAuth()
        let response: V4.UploadImageResponse = try await http.upload(
            to: http.apiBase.appending(path: "image"), field: "images[]",
            filename: filename, mimeType: mimeType, data: data)
        guard let url = URL(string: response.image_url), SafeLinks.isWebURL(url) else {
            throw LemmyError.decoding("Upload returned no usable URL")
        }
        return UploadedImage(url: url, filename: response.filename)
    }

    public func deleteImage(_ image: UploadedImage) async throws {
        try requireAuth()
        let _: IgnoredResponse = try await http.send(
            .delete, "account/media", body: V4.DeleteMediaBody(filename: image.filename))
    }

    public func searchCommunities(_ term: String, limit: Int) async throws -> [Community] {
        var items: [URLQueryItem] = []
        let search = CommunitySearchTerm(term)
        items.add("search_term", search.query)
        items.add("type_", "communities")
        items.add("listing_type", "all")
        items.add("limit", limit)
        let response: V4.SearchResponse = try await http.get("search", query: items)
        let found = search.ranked((response.communities ?? []).map(\.community.model))
        return try await search.addingExactMatch(to: found) { address in
            let response: V4.CommunityResponse = try await http.get("community", query: [URLQueryItem(name: "name", value: address)])
            return response.community_view.community.model
        }
    }

    public func searchPosts(_ term: String, limit: Int) async throws -> [Post] {
        try await searchPosts(term, communityID: nil, limit: limit)
    }

    public func searchPosts(_ term: String, communityID: Int, limit: Int) async throws -> [Post] {
        try await searchPosts(term, communityID: Optional(communityID), limit: limit)
    }

    public func communities(_ query: CommunityListQuery) async throws -> Page<CommunityListItem> {
        var items: [URLQueryItem] = []
        items.add("type_", query.listing.v4)
        items.add("sort", query.sort.v4)
        items.add("show_nsfw", query.showNSFW)
        items.add("page_cursor", query.cursor)
        items.add("limit", query.limit)
        let response: V4.CommunityListResponse = try await http.get("community/list", query: items)
        let found = response.items.map(\.item)
        // An empty page can still carry a cursor; stop there rather than loop.
        return Page(items: found, nextCursor: found.isEmpty ? nil : response.next_page)
    }

    public func community(id: Int) async throws -> CommunityDetails {
        let response: V4.CommunityDetailsResponse = try await http.get(
            "community", query: [URLQueryItem(name: "id", value: "\(id)")])
        return response.details
    }

    private func searchPosts(_ term: String, communityID: Int?, limit: Int) async throws -> [Post] {
        var items: [URLQueryItem] = []
        items.add("search_term", term)
        if let communityID { items.add("community_id", communityID) }
        items.add("type_", "posts")
        items.add("listing_type", "all")
        items.add("limit", limit)
        let response: V4.SearchResponse = try await http.get("search", query: items)
        return (response.posts ?? []).map(\.model)
    }

    public func searchPeople(_ term: String, limit: Int) async throws -> [Person] {
        let search = PersonSearchTerm(term)
        guard !search.name.isEmpty else { return [] }
        var items: [URLQueryItem] = []
        // An address makes the server look the person up, on their instance if need be.
        items.add("search_term", search.handle ?? search.name)
        items.add("type_", "users")
        items.add("listing_type", "all")
        items.add("limit", limit)
        let response: V4.SearchResponse = try await http.get("search", query: items)
        var people = (response.persons ?? []).map(\.person.model)
        var resolved = response.resolve?.object
        // The search only looks up links, so an address is looked up on its own.
        if resolved == nil, let handle = search.handle, let address = LemmyLink.lookupAddress(in: handle) {
            resolved = try? await resolve(address)
        }
        if case let .person(person)? = resolved {
            people.removeAll { $0.id == person.id }
            people.insert(person, at: 0)
        }
        return search.ranked(people)
    }

    // MARK: Profiles

    public func personProfile(id: Int) async throws -> PersonProfile {
        let response: V4.PersonDetailsResponse = try await http.get(
            "person", query: [URLQueryItem(name: "person_id", value: "\(id)")])
        return response.profile
    }

    private func personContent<Item: Decodable>(
        _ path: String, id: Int?, type: String, cursor: String?
    ) async throws -> V4.Paged<Item> {
        var items: [URLQueryItem] = []
        items.add("person_id", id)
        items.add("type_", type)
        items.add("page_cursor", cursor)
        items.add("limit", PageNumber.size)
        return try await http.get(path, query: items)
    }

    public func personPosts(id: Int, cursor: String?) async throws -> Page<Post> {
        let response: V4.Paged<V4.PostView> = try await personContent("person/content", id: id, type: "posts", cursor: cursor)
        return Page(items: response.items.map(\.model), nextCursor: response.next_page)
    }

    public func personComments(id: Int, cursor: String?) async throws -> Page<Comment> {
        let response: V4.Paged<V4.CommentView> = try await personContent("person/content", id: id, type: "comments", cursor: cursor)
        return Page(items: response.items.map(\.model), nextCursor: response.next_page)
    }

    public func savedPosts(cursor: String?) async throws -> Page<Post> {
        try requireAuth()
        let response: V4.Paged<V4.PostView> = try await personContent("account/saved", id: nil, type: "posts", cursor: cursor)
        return Page(items: response.items.map(\.model), nextCursor: response.next_page)
    }

    public func savedComments(cursor: String?) async throws -> Page<Comment> {
        try requireAuth()
        let response: V4.Paged<V4.CommentView> = try await personContent("account/saved", id: nil, type: "comments", cursor: cursor)
        return Page(items: response.items.map(\.model), nextCursor: response.next_page)
    }

    public func saveProfile(displayName: String, bio: String) async throws {
        try requireAuth()
        let body = V4.SaveUserSettingsBody(display_name: displayName, bio: bio)
        let _: IgnoredResponse = try await http.send(.put, "account/settings/save", body: body)
    }

    public func setProfileImage(_ kind: ProfileImageKind, data: Data, filename: String, mimeType: String) async throws {
        try requireAuth()
        let _: IgnoredResponse = try await http.upload(
            to: http.apiBase.appending(path: Self.imagePath(kind)), field: "images[]",
            filename: filename, mimeType: mimeType, data: data)
    }

    public func removeProfileImage(_ kind: ProfileImageKind) async throws {
        try requireAuth()
        try await http.callWithoutBody(.delete, url: http.apiBase.appending(path: Self.imagePath(kind)))
    }

    private static func imagePath(_ kind: ProfileImageKind) -> String {
        switch kind {
        case .avatar: "account/avatar"
        case .banner: "account/banner"
        }
    }

    // MARK: Safety

    public func block(personID: Int, _ block: Bool) async throws {
        try requireAuth()
        let _: IgnoredResponse = try await http.send(
            .post, "account/block/person", body: V4.BlockPersonBody(person_id: personID, block: block))
    }

    public func block(communityID: Int, _ block: Bool) async throws {
        try requireAuth()
        let _: IgnoredResponse = try await http.send(
            .post, "account/block/community", body: V4.BlockCommunityBody(community_id: communityID, block: block))
    }

    public func block(instanceID: Int, _ block: Bool) async throws {
        try requireAuth()
        let body = V4.BlockInstanceBody(instance_id: instanceID, block: block)
        let _: IgnoredResponse = try await http.send(.post, "account/block/instance/communities", body: body)
        let _: IgnoredResponse = try await http.send(.post, "account/block/instance/persons", body: body)
    }

    public func report(postID: Int, reason: String) async throws {
        try requireAuth()
        let _: IgnoredResponse = try await http.send(
            .post, "post/report", body: V4.PostReportBody(post_id: postID, reason: reason))
    }

    public func report(commentID: Int, reason: String) async throws {
        try requireAuth()
        let _: IgnoredResponse = try await http.send(
            .post, "comment/report", body: V4.CommentReportBody(comment_id: commentID, reason: reason))
    }

    private func requireAuth() throws {
        if !isAuthenticated { throw LemmyError.notLoggedIn }
    }
}
