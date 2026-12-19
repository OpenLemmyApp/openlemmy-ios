import Foundation

/// Talks to instances on Lemmy 0.19.x through `/api/v3`.
public struct LemmyV3Client: LemmyClient {
    public let host: String
    public let apiVersion: APIVersion = .v3
    let http: HTTPClient
    private let session: URLSession

    public init(host: String, token: String? = nil, session: URLSession) {
        self.host = host
        self.session = session
        self.http = HTTPClient(
            apiBase: OnionAddress.baseURL(host: host)!.appending(path: "api/v3"),
            token: token,
            session: session
        )
    }

    public var isAuthenticated: Bool { http.token != nil }

    public func authenticated(with token: String?) -> LemmyV3Client {
        LemmyV3Client(host: host, token: token, session: session)
    }

    // MARK: Instance and account

    public func instanceInfo() async throws -> InstanceInfo {
        let site: V3.GetSiteResponse = try await http.get("site")
        return site.model(host: host)
    }

    public func myUser() async throws -> MyUser? {
        guard isAuthenticated else { return nil }
        let site: V3.GetSiteResponse = try await http.get("site")
        return site.my_user?.model
    }

    /// Lemmy 0.19 has no sign-in services.
    public func startOAuth(with provider: OAuthProvider) throws -> OAuthAttempt { throw LemmyError.unsupported }
    public func signIn(with oauth: OAuthSignIn) async throws -> LoginResult { throw LemmyError.unsupported }

    public func login(username: String, password: String, totp: String?) async throws -> LoginResult {
        let body = V3.LoginBody(username_or_email: username, password: password, totp_2fa_token: totp.nilIfBlank)
        let response: V3.LoginResponse = try await http.send(.post, "user/login", body: body)
        return LoginResult(
            token: response.jwt,
            registrationCreated: response.registration_created ?? false,
            verifyEmailSent: response.verify_email_sent ?? false
        )
    }

    public func logout() async throws {
        let _: IgnoredResponse = try await http.send(.post, "user/logout", body: V3.EmptyBody())
    }

    public func deleteAccount(password: String, deleteContent: Bool) async throws {
        try requireAuth()
        let body = V3.DeleteAccountBody(password: password, delete_content: deleteContent)
        let _: IgnoredResponse = try await http.send(.post, "user/delete_account", body: body)
    }

    // MARK: Reading

    public func posts(_ query: PostQuery) async throws -> Page<Post> {
        var items: [URLQueryItem] = []
        items.add("type_", query.listing.v3)
        items.add("sort", query.sort.v3)
        items.add("limit", query.limit)
        items.add("page_cursor", query.cursor)
        switch query.community {
        case let .id(id): items.add("community_id", id)
        case let .name(name): items.add("community_name", name)
        case nil: break
        }
        let response: V3.GetPostsResponse = try await http.get("post/list", query: items)
        return Page(items: response.posts.map(\.model), nextCursor: response.next_page)
    }

    public func post(id: Int) async throws -> Post {
        let response: V3.PostResponse = try await http.get("post", query: [URLQueryItem(name: "id", value: "\(id)")])
        return response.post_view.model
    }

    public func comments(_ query: CommentQuery) async throws -> [Comment] {
        var items: [URLQueryItem] = []
        items.add("post_id", query.postID)
        items.add("parent_id", query.parentID)
        items.add("sort", query.sort.v3)
        items.add("max_depth", query.maxDepth)
        items.add("limit", query.limit)
        items.add("type_", "All")
        let response: V3.GetCommentsResponse = try await http.get("comment/list", query: items)
        return response.comments.map(\.model)
    }

    // MARK: Interaction

    public func vote(postID: Int, _ vote: Vote) async throws -> Post {
        try requireAuth()
        let response: V3.PostResponse = try await http.send(
            .post, "post/like", body: V3.PostLikeBody(post_id: postID, score: vote.rawValue))
        return response.post_view.model
    }

    public func vote(commentID: Int, _ vote: Vote) async throws -> Comment {
        try requireAuth()
        let response: V3.CommentResponse = try await http.send(
            .post, "comment/like", body: V3.CommentLikeBody(comment_id: commentID, score: vote.rawValue))
        return response.comment_view.model
    }

    public func save(postID: Int, _ save: Bool) async throws -> Post {
        try requireAuth()
        let response: V3.PostResponse = try await http.send(
            .put, "post/save", body: V3.SavePostBody(post_id: postID, save: save))
        return response.post_view.model
    }

    public func save(commentID: Int, _ save: Bool) async throws -> Comment {
        try requireAuth()
        let response: V3.CommentResponse = try await http.send(
            .put, "comment/save", body: V3.SaveCommentBody(comment_id: commentID, save: save))
        return response.comment_view.model
    }

    public func createComment(postID: Int, parentID: Int?, content: String) async throws -> Comment {
        try requireAuth()
        let response: V3.CommentResponse = try await http.send(
            .post, "comment", body: V3.CreateCommentBody(content: content, post_id: postID, parent_id: parentID))
        return response.comment_view.model
    }

    public func follow(communityID: Int, _ follow: Bool) async throws {
        try requireAuth()
        let _: IgnoredResponse = try await http.send(
            .post, "community/follow", body: V3.FollowBody(community_id: communityID, follow: follow))
    }

    // MARK: Writing

    public func createPost(_ draft: PostDraft) async throws -> Post {
        try requireAuth()
        let body = V3.CreatePostBody(
            name: draft.title.trimmingCharacters(in: .whitespacesAndNewlines), community_id: draft.communityID,
            url: draft.url?.absoluteString, body: draft.body.nilIfBlank, nsfw: draft.isNSFW,
            alt_text: draft.altText.nilIfBlank
        )
        let response: V3.PostResponse = try await http.send(.post, "post", body: body)
        return response.post_view.model
    }

    public func editPost(id: Int, _ draft: PostDraft) async throws -> Post {
        try requireAuth()
        // When editing, a missing field means "keep it", so cleared fields are sent as ""
        // which Lemmy reads as "remove it".
        let body = V3.EditPostBody(
            post_id: id, name: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
            url: draft.url?.absoluteString ?? "", body: draft.body.nilIfBlank ?? "", nsfw: draft.isNSFW,
            alt_text: draft.altText.nilIfBlank ?? ""
        )
        let response: V3.PostResponse = try await http.send(.put, "post", body: body)
        return response.post_view.model
    }

    public func deletePost(id: Int, _ deleted: Bool) async throws -> Post {
        try requireAuth()
        let response: V3.PostResponse = try await http.send(
            .post, "post/delete", body: V3.DeletePostBody(post_id: id, deleted: deleted))
        return response.post_view.model
    }

    public func editComment(id: Int, content: String) async throws -> Comment {
        try requireAuth()
        let response: V3.CommentResponse = try await http.send(
            .put, "comment", body: V3.EditCommentBody(comment_id: id, content: content))
        return response.comment_view.model
    }

    public func deleteComment(id: Int, _ deleted: Bool) async throws -> Comment {
        try requireAuth()
        let response: V3.CommentResponse = try await http.send(
            .post, "comment/delete", body: V3.DeleteCommentBody(comment_id: id, deleted: deleted))
        return response.comment_view.model
    }

    public func uploadImage(_ data: Data, filename: String, mimeType: String) async throws -> UploadedImage {
        try requireAuth()
        // Lemmy 0.19 proxies pict-rs at /pictrs/image, outside /api/v3.
        let endpoint = URL(string: "https://\(host)/pictrs/image")!
        let response: V3.PictrsResponse = try await http.upload(
            to: endpoint, field: "images[]", filename: filename, mimeType: mimeType, data: data)
        guard response.msg == "ok", let uploaded = response.files?.first,
              UploadedImage.isSafePathPart(uploaded.file),
              let url = URL(string: "https://\(host)/pictrs/image/\(uploaded.file)") else {
            throw LemmyError.server(code: response.msg ?? "upload_failed", message: nil, status: 200)
        }
        let token = uploaded.delete_token.flatMap { UploadedImage.isSafePathPart($0) ? $0 : nil }
        return UploadedImage(url: url, filename: uploaded.file, deleteToken: token)
    }

    public func deleteImage(_ image: UploadedImage) async throws {
        try requireAuth()
        guard let token = image.deleteToken, UploadedImage.isSafePathPart(token),
              UploadedImage.isSafePathPart(image.filename),
              let url = URL(string: "https://\(host)/pictrs/image/delete/\(token)/\(image.filename)") else {
            throw LemmyError.decoding("This upload cannot be deleted")
        }
        try await http.callWithoutBody(.get, url: url)
    }

    public func searchCommunities(_ term: String, limit: Int) async throws -> [Community] {
        var items: [URLQueryItem] = []
        let search = CommunitySearchTerm(term)
        items.add("q", search.query)
        items.add("type_", "Communities")
        items.add("listing_type", "All")
        items.add("sort", "TopAll")
        items.add("limit", limit)
        let response: V3.SearchResponse = try await http.get("search", query: items)
        let found = search.ranked((response.communities ?? []).map { $0.community.model(subscribers: $0.counts?.subscribers) })
        return try await search.addingExactMatch(to: found) { address in
            let response: V3.CommunityResponse = try await http.get("community", query: [URLQueryItem(name: "name", value: address)])
            let view = response.community_view
            return view.community.model(subscribers: view.counts?.subscribers)
        }
    }

    public func searchPosts(_ term: String, limit: Int) async throws -> [Post] {
        try await searchPosts(term, communityID: nil, limit: limit)
    }

    public func searchPosts(_ term: String, communityID: Int, limit: Int) async throws -> [Post] {
        try await searchPosts(term, communityID: Optional(communityID), limit: limit)
    }

    public func community(id: Int) async throws -> CommunityDetails {
        let response: V3.CommunityDetailsResponse = try await http.get(
            "community", query: [URLQueryItem(name: "id", value: "\(id)")])
        return response.details
    }

    public func communities(_ query: CommunityListQuery) async throws -> Page<CommunityListItem> {
        // v3 pages by number; the number travels as the cursor.
        let page = query.cursor.flatMap(Int.init) ?? 1
        var items: [URLQueryItem] = []
        items.add("type_", query.listing.v3)
        items.add("sort", query.sort.v3)
        items.add("show_nsfw", query.showNSFW)
        items.add("page", page)
        items.add("limit", query.limit)
        let response: V3.CommunityListResponse = try await http.get("community/list", query: items)
        let found = response.communities.map(\.item)
        return Page(items: found, nextCursor: found.count < query.limit ? nil : String(page + 1))
    }

    private func searchPosts(_ term: String, communityID: Int?, limit: Int) async throws -> [Post] {
        var items: [URLQueryItem] = []
        items.add("q", term)
        if let communityID { items.add("community_id", communityID) }
        items.add("type_", "Posts")
        items.add("listing_type", "All")
        items.add("sort", "TopAll")
        items.add("limit", limit)
        let response: V3.SearchResponse = try await http.get("search", query: items)
        return (response.posts ?? []).map(\.model)
    }

    public func searchPeople(_ term: String, limit: Int) async throws -> [Person] {
        let search = PersonSearchTerm(term)
        guard !search.name.isEmpty else { return [] }
        var items: [URLQueryItem] = []
        items.add("q", search.name)
        items.add("type_", "Users")
        items.add("listing_type", "All")
        items.add("sort", "TopAll")
        items.add("limit", limit)
        let response: V3.SearchResponse = try await http.get("search", query: items)
        var found = search.ranked((response.users ?? []).map(\.person.model))
        if let handle = search.handle, let host = search.host,
           !found.contains(where: { $0.name.lowercased() == search.name.lowercased() && $0.host?.lowercased() == host }),
           let exact = await lookUpPerson(name: search.name, host: host, handle: handle) {
            found = [exact] + found.filter { $0.id != exact.id }
        }
        return found
    }

    /// Known here already, or fetched from their instance (only for signed-in users).
    private func lookUpPerson(name: String, host: String, handle: String) async -> Person? {
        var items: [URLQueryItem] = []
        items.add("username", "\(name)@\(host)")
        items.add("limit", 1)
        if let known: V3.PersonDetailsResponse = try? await http.get("user", query: items) {
            return known.person_view.person.model
        }
        guard isAuthenticated,
              let resolved: V3.ResolvePersonResponse = try? await http.get(
                "resolve_object", query: [URLQueryItem(name: "q", value: handle)])
        else { return nil }
        return resolved.person?.person.model
    }

    // MARK: Profiles

    public func personProfile(id: Int) async throws -> PersonProfile {
        var items: [URLQueryItem] = []
        items.add("person_id", id)
        items.add("limit", 1)
        let response: V3.PersonDetailsResponse = try await http.get("user", query: items)
        return response.profile
    }

    private func personDetails(id: Int, cursor: String?) async throws -> (V3.PersonDetailsResponse, Int) {
        let page = PageNumber.current(cursor)
        var items: [URLQueryItem] = []
        items.add("person_id", id)
        items.add("sort", "New")
        items.add("page", page)
        items.add("limit", PageNumber.size)
        return (try await http.get("user", query: items), page)
    }

    public func personPosts(id: Int, cursor: String?) async throws -> Page<Post> {
        let (response, page) = try await personDetails(id: id, cursor: cursor)
        let posts = (response.posts ?? []).map(\.model)
        return Page(items: posts, nextCursor: PageNumber.next(after: page, received: posts.count))
    }

    public func personComments(id: Int, cursor: String?) async throws -> Page<Comment> {
        let (response, page) = try await personDetails(id: id, cursor: cursor)
        let comments = (response.comments ?? []).map(\.model)
        return Page(items: comments, nextCursor: PageNumber.next(after: page, received: comments.count))
    }

    public func savedPosts(cursor: String?) async throws -> Page<Post> {
        try requireAuth()
        let page = PageNumber.current(cursor)
        var items: [URLQueryItem] = []
        items.add("saved_only", "true")
        items.add("type_", "All")
        items.add("sort", "New")
        items.add("page", page)
        items.add("limit", PageNumber.size)
        let response: V3.GetPostsResponse = try await http.get("post/list", query: items)
        let posts = response.posts.map(\.model)
        return Page(items: posts, nextCursor: PageNumber.next(after: page, received: posts.count))
    }

    public func savedComments(cursor: String?) async throws -> Page<Comment> {
        try requireAuth()
        let page = PageNumber.current(cursor)
        var items: [URLQueryItem] = []
        items.add("saved_only", "true")
        items.add("type_", "All")
        items.add("sort", "New")
        items.add("page", page)
        items.add("limit", PageNumber.size)
        let response: V3.GetCommentsResponse = try await http.get("comment/list", query: items)
        let comments = response.comments.map(\.model)
        return Page(items: comments, nextCursor: PageNumber.next(after: page, received: comments.count))
    }

    public func saveProfile(displayName: String, bio: String) async throws {
        try requireAuth()
        let body = V3.SaveUserSettingsBody(display_name: displayName, bio: bio)
        let _: IgnoredResponse = try await http.send(.put, "user/save_user_settings", body: body)
    }

    public func setProfileImage(_ kind: ProfileImageKind, data: Data, filename: String, mimeType: String) async throws {
        // Lemmy 0.19 has no profile image endpoint: upload, then point the setting at it.
        let image = try await uploadImage(data, filename: filename, mimeType: mimeType)
        do {
            try await saveProfileImageURL(kind, image.url.absoluteString)
        } catch {
            try? await deleteImage(image)
            throw error
        }
    }

    public func removeProfileImage(_ kind: ProfileImageKind) async throws {
        try await saveProfileImageURL(kind, "")
    }

    private func saveProfileImageURL(_ kind: ProfileImageKind, _ url: String) async throws {
        try requireAuth()
        var body = V3.SaveUserSettingsBody()
        switch kind {
        case .avatar: body.avatar = url
        case .banner: body.banner = url
        }
        let _: IgnoredResponse = try await http.send(.put, "user/save_user_settings", body: body)
    }

    // MARK: Safety

    public func block(personID: Int, _ block: Bool) async throws {
        try requireAuth()
        let _: IgnoredResponse = try await http.send(
            .post, "user/block", body: V3.BlockPersonBody(person_id: personID, block: block))
    }

    public func block(communityID: Int, _ block: Bool) async throws {
        try requireAuth()
        let _: IgnoredResponse = try await http.send(
            .post, "community/block", body: V3.BlockCommunityBody(community_id: communityID, block: block))
    }

    public func block(instanceID: Int, _ block: Bool) async throws {
        try requireAuth()
        let _: IgnoredResponse = try await http.send(
            .post, "site/block", body: V3.BlockInstanceBody(instance_id: instanceID, block: block))
    }

    public func report(postID: Int, reason: String) async throws {
        try requireAuth()
        let _: IgnoredResponse = try await http.send(
            .post, "post/report", body: V3.PostReportBody(post_id: postID, reason: reason))
    }

    public func report(commentID: Int, reason: String) async throws {
        try requireAuth()
        let _: IgnoredResponse = try await http.send(
            .post, "comment/report", body: V3.CommentReportBody(comment_id: commentID, reason: reason))
    }

    private func requireAuth() throws {
        if !isAuthenticated { throw LemmyError.notLoggedIn }
    }
}
