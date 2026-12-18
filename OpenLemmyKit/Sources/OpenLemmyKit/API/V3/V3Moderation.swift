import Foundation

// Running a community on Lemmy 0.19.

extension V3 {
    struct RemovePostBody: Encodable { let post_id: Int; let removed: Bool; let reason: String? }
    struct RemoveCommentBody: Encodable { let comment_id: Int; let removed: Bool; let reason: String? }
    struct LockPostBody: Encodable { let post_id: Int; let locked: Bool }
    struct FeaturePostBody: Encodable { let post_id: Int; let featured: Bool; let feature_type: String }
    struct DistinguishCommentBody: Encodable { let comment_id: Int; let distinguished: Bool }
    struct BanFromCommunityBody: Encodable {
        let community_id: Int
        let person_id: Int
        let ban: Bool
        let remove_data: Bool?
        let reason: String?
        /// Seconds since 1970.
        let expires: Int?
    }
    struct AddModBody: Encodable { let community_id: Int; let person_id: Int; let added: Bool }
    struct ModeratorsResponse: Decodable {
        struct ModeratorView: Decodable { let moderator: Person }
        let moderators: [ModeratorView]
    }
    struct TransferCommunityBody: Encodable { let community_id: Int; let person_id: Int }
    struct DeleteCommunityBody: Encodable { let community_id: Int; let deleted: Bool }
    struct ResolveReportBody: Encodable { let report_id: Int; let resolved: Bool }
    /// Only the fields set are sent; the instance leaves the rest as it is.
    struct CommunityBody: Encodable {
        var community_id: Int?
        var name: String?
        var title: String?
        var description: String?
        var icon: String?
        var banner: String?
        var nsfw: Bool?
        var posting_restricted_to_mods: Bool?
    }

    struct PostReport: Decodable {
        let id: Int
        let reason: String
        let resolved: Bool
        let published: Date
        let original_post_name: String?
        let original_post_url: String?
        let original_post_body: String?
    }
    struct CommentReport: Decodable {
        let id: Int
        let reason: String
        let resolved: Bool
        let published: Date
        let original_comment_text: String?
    }
    /// `creator` is who reported it, `post_creator` who wrote it.
    struct PostReportView: Decodable {
        let post_report: PostReport
        let post: Post
        let community: Community
        let creator: Person
        let post_creator: Person
        let resolver: Person?
        let creator_is_admin: Bool?
        let creator_is_moderator: Bool?
        let creator_banned_from_community: Bool?
        let counts: PostCounts?

        var model: Report {
            let view = PostView(
                post: post, creator: post_creator, community: community, counts: counts, image_details: nil,
                subscribed: nil, saved: nil, read: nil, hidden: nil, my_vote: nil,
                creator_is_admin: creator_is_admin, creator_is_moderator: creator_is_moderator,
                creator_banned_from_community: creator_banned_from_community, unread_comments: nil)
            return Report(
                reportID: post_report.id, subject: .post(view.model), community: community.model(),
                reason: post_report.reason, published: post_report.published, reporter: creator.model,
                isResolved: post_report.resolved, resolver: resolver?.model,
                originalText: Report.postText(
                    title: post_report.original_post_name ?? "", body: post_report.original_post_body,
                    url: post_report.original_post_url))
        }
    }
    struct CommentReportView: Decodable {
        let comment_report: CommentReport
        let comment: Comment
        let post: PostRef
        let community: Community
        let creator: Person
        let comment_creator: Person
        let resolver: Person?
        let creator_is_admin: Bool?
        let creator_is_moderator: Bool?
        let creator_banned_from_community: Bool?
        let counts: CommentCounts?

        var model: Report {
            let view = CommentView(
                comment: comment, creator: comment_creator, post: post, community: community, counts: counts,
                saved: nil, my_vote: nil, creator_is_admin: creator_is_admin,
                creator_is_moderator: creator_is_moderator,
                creator_banned_from_community: creator_banned_from_community)
            return Report(
                reportID: comment_report.id, subject: .comment(view.model), community: community.model(),
                reason: comment_report.reason, published: comment_report.published, reporter: creator.model,
                isResolved: comment_report.resolved, resolver: resolver?.model,
                originalText: comment_report.original_comment_text ?? "")
        }
    }
    struct PostReportsResponse: Decodable { let post_reports: [PostReportView] }
    struct CommentReportsResponse: Decodable { let comment_reports: [CommentReportView] }
    struct ReportCountResponse: Decodable {
        let post_reports: Int?
        let comment_reports: Int?
        /// Only sent to admins.
        let private_message_reports: Int?
    }
    /// `score` is 1 for an upvote and -1 for a downvote.
    struct VoteView: Decodable {
        let creator: Person
        let creator_banned_from_community: Bool?
        let score: Int

        var model: VoteRecord {
            var voter = creator.model
            voter.isBannedFromCommunity = creator_banned_from_community ?? false
            return VoteRecord(voter: voter, isUpvote: score > 0)
        }
    }
    struct PostLikesResponse: Decodable { let post_likes: [VoteView] }
    struct CommentLikesResponse: Decodable { let comment_likes: [VoteView] }
}

extension LemmyV3Client {
    public func remove(postID: Int, _ removed: Bool, reason: String) async throws -> Post {
        try requireSignIn()
        let response: V3.PostResponse = try await http.send(
            .post, "post/remove", body: V3.RemovePostBody(post_id: postID, removed: removed, reason: reason.nilIfBlank))
        return response.post_view.model
    }

    public func remove(commentID: Int, _ removed: Bool, reason: String) async throws -> Comment {
        try requireSignIn()
        let response: V3.CommentResponse = try await http.send(
            .post, "comment/remove", body: V3.RemoveCommentBody(comment_id: commentID, removed: removed, reason: reason.nilIfBlank))
        return response.comment_view.model
    }

    public func lock(postID: Int, _ locked: Bool) async throws -> Post {
        try requireSignIn()
        let response: V3.PostResponse = try await http.send(
            .post, "post/lock", body: V3.LockPostBody(post_id: postID, locked: locked))
        return response.post_view.model
    }

    public func pin(postID: Int, _ pinned: Bool, in place: PinPlace) async throws -> Post {
        try requireSignIn()
        let type = place == .community ? "Community" : "Local"
        let response: V3.PostResponse = try await http.send(
            .post, "post/feature", body: V3.FeaturePostBody(post_id: postID, featured: pinned, feature_type: type))
        return response.post_view.model
    }

    public func distinguish(commentID: Int, _ distinguished: Bool) async throws -> Comment {
        try requireSignIn()
        let response: V3.CommentResponse = try await http.send(
            .post, "comment/distinguish", body: V3.DistinguishCommentBody(comment_id: commentID, distinguished: distinguished))
        return response.comment_view.model
    }

    public func setBan(_ ban: CommunityBan) async throws {
        try requireSignIn()
        // Lemmy 0.19 removes the content whenever `remove_data` is true, also when a ban is
        // lifted, so it must never go out with an unban.
        let body = V3.BanFromCommunityBody(
            community_id: ban.communityID, person_id: ban.personID, ban: ban.isBanned,
            remove_data: ban.isBanned ? ban.includesContent : nil, reason: ban.reason.nilIfBlank,
            expires: ban.isBanned ? ban.expires.map { Int($0.timeIntervalSince1970) } : nil)
        let _: IgnoredResponse = try await http.send(.post, "community/ban_user", body: body)
    }

    public func setModerator(personID: Int, communityID: Int, _ added: Bool) async throws -> [Person] {
        try requireSignIn()
        let response: V3.ModeratorsResponse = try await http.send(
            .post, "community/mod", body: V3.AddModBody(community_id: communityID, person_id: personID, added: added))
        return response.moderators.map(\.moderator.model)
    }

    public func transferCommunity(id: Int, to personID: Int) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(
            .post, "community/transfer", body: V3.TransferCommunityBody(community_id: id, person_id: personID))
    }

    public func reports(communityID: Int?, unresolvedOnly: Bool, cursor: String?) async throws -> Page<Report> {
        try requireSignIn()
        let page = PageNumber.current(cursor)
        var items: [URLQueryItem] = []
        items.add("community_id", communityID)
        items.add("unresolved_only", unresolvedOnly)
        items.add("page", page)
        items.add("limit", PageNumber.size)
        // Two lists, paged side by side and put in one order.
        async let postReports: V3.PostReportsResponse = http.get("post/report/list", query: items)
        async let commentReports: V3.CommentReportsResponse = http.get("comment/report/list", query: items)
        let posts = try await postReports.post_reports.map(\.model)
        let comments = try await commentReports.comment_reports.map(\.model)
        // The instance's own order: what waits longest first, or else newest first.
        let sorted = (posts + comments).sorted {
            unresolvedOnly ? $0.published < $1.published : $0.published > $1.published
        }
        return Page(items: sorted, nextCursor: PageNumber.next(after: page, received: max(posts.count, comments.count)))
    }

    public func moderationCounts(asAdmin: Bool) async throws -> ModerationCounts {
        guard isAuthenticated else { return ModerationCounts() }
        async let reports: V3.ReportCountResponse = http.get("user/report_count")
        // Only admins may ask; a failure here must not hide the report count.
        let applications: Int = if asAdmin {
            ((try? await http.get("admin/registration_application/count")) as V3.ApplicationCountResponse?)?
                .registration_applications ?? 0
        } else { 0 }
        let response = try await reports
        return ModerationCounts(
            reports: (response.post_reports ?? 0) + (response.comment_reports ?? 0), applications: applications,
            messageReports: asAdmin ? response.private_message_reports ?? 0 : 0)
    }

    public func votes(postID: Int, cursor: String?) async throws -> Page<VoteRecord> {
        try requireSignIn()
        let page = PageNumber.current(cursor)
        let response: V3.PostLikesResponse = try await http.get("post/like/list", query: Self.voteQuery("post_id", postID, page))
        return Page(items: response.post_likes.map(\.model), nextCursor: PageNumber.next(after: page, received: response.post_likes.count))
    }

    public func votes(commentID: Int, cursor: String?) async throws -> Page<VoteRecord> {
        try requireSignIn()
        let page = PageNumber.current(cursor)
        let response: V3.CommentLikesResponse = try await http.get(
            "comment/like/list", query: Self.voteQuery("comment_id", commentID, page))
        return Page(items: response.comment_likes.map(\.model), nextCursor: PageNumber.next(after: page, received: response.comment_likes.count))
    }

    private static func voteQuery(_ key: String, _ id: Int, _ page: Int) -> [URLQueryItem] {
        var items: [URLQueryItem] = []
        items.add(key, id)
        items.add("page", page)
        items.add("limit", PageNumber.size)
        return items
    }

    public func lock(commentID: Int, _ locked: Bool, reason: String) async throws -> Comment { throw LemmyError.unsupported }
    public func warn(postID: Int, reason: String) async throws { throw LemmyError.unsupported }
    public func warn(commentID: Int, reason: String) async throws { throw LemmyError.unsupported }
    public func moderatorEdit(postID: Int, isNSFW: Bool, tagIDs: [Int]) async throws -> Post { throw LemmyError.unsupported }
    public func createTag(communityID: Int, _ draft: TagDraft) async throws -> PostTag { throw LemmyError.unsupported }
    public func editTag(id: Int, _ draft: TagDraft) async throws -> PostTag { throw LemmyError.unsupported }
    public func deleteTag(id: Int, _ deleted: Bool) async throws { throw LemmyError.unsupported }
    public func pendingFollowers(waitingOnly: Bool, cursor: String?) async throws -> Page<PendingFollower> {
        throw LemmyError.unsupported
    }
    public func approve(followerID: Int, communityID: Int, _ approved: Bool) async throws { throw LemmyError.unsupported }
    public func report(communityID: Int, reason: String) async throws { throw LemmyError.unsupported }

    public func resolve(_ report: Report, _ resolved: Bool) async throws {
        try requireSignIn()
        let path = switch report.subject {
        case .post: "post/report/resolve"
        case .comment: "comment/report/resolve"
        }
        let _: IgnoredResponse = try await http.send(
            .put, path, body: V3.ResolveReportBody(report_id: report.reportID, resolved: resolved))
    }

    public func createCommunity(_ draft: CommunityDraft) async throws -> Community {
        try requireSignIn()
        let body = V3.CommunityBody(
            name: draft.name, title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
            description: draft.sidebar.nilIfBlank, nsfw: draft.isNSFW,
            posting_restricted_to_mods: draft.postingRestrictedToMods)
        let response: V3.CommunityResponse = try await http.send(.post, "community", body: body)
        return response.community_view.community.model()
    }

    public func editCommunity(id: Int, _ new: CommunityDraft, from old: CommunityDraft) async throws {
        try requireSignIn()
        var body = V3.CommunityBody(community_id: id)
        if new.title != old.title { body.title = new.title.trimmingCharacters(in: .whitespacesAndNewlines) }
        // An empty text clears the field.
        if new.sidebar != old.sidebar { body.description = new.sidebar }
        if new.isNSFW != old.isNSFW { body.nsfw = new.isNSFW }
        if new.postingRestrictedToMods != old.postingRestrictedToMods {
            body.posting_restricted_to_mods = new.postingRestrictedToMods
        }
        let _: IgnoredResponse = try await http.send(.put, "community", body: body)
    }

    public func deleteCommunity(id: Int, _ deleted: Bool) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(
            .post, "community/delete", body: V3.DeleteCommunityBody(community_id: id, deleted: deleted))
    }

    public func setCommunityImage(
        _ kind: CommunityImageKind, communityID: Int, data: Data, filename: String, mimeType: String
    ) async throws {
        // Lemmy 0.19 has no endpoint for these: upload, then point the community at it.
        let image = try await uploadImage(data, filename: filename, mimeType: mimeType)
        do {
            try await saveCommunityImageURL(kind, communityID: communityID, image.url.absoluteString)
        } catch {
            try? await deleteImage(image)
            throw error
        }
    }

    public func removeCommunityImage(_ kind: CommunityImageKind, communityID: Int) async throws {
        try await saveCommunityImageURL(kind, communityID: communityID, "")
    }

    private func saveCommunityImageURL(_ kind: CommunityImageKind, communityID: Int, _ url: String) async throws {
        try requireSignIn()
        var body = V3.CommunityBody(community_id: communityID)
        switch kind {
        case .icon: body.icon = url
        case .banner: body.banner = url
        }
        let _: IgnoredResponse = try await http.send(.put, "community", body: body)
    }
}
