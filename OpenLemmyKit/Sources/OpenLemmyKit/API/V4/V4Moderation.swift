import Foundation

// Running a community on Lemmy 1.0.

extension V4 {
    struct RemovePostBody: Encodable { let post_id: Int; let removed: Bool; let reason: String }
    struct RemoveCommentBody: Encodable { let comment_id: Int; let removed: Bool; let reason: String }
    struct LockPostBody: Encodable { let post_id: Int; let locked: Bool; let reason: String }
    struct FeaturePostBody: Encodable { let post_id: Int; let featured: Bool; let feature_type: String }
    struct DistinguishCommentBody: Encodable { let comment_id: Int; let distinguished: Bool }
    struct BanFromCommunityBody: Encodable {
        let community_id: Int
        let person_id: Int
        let ban: Bool
        let remove_or_restore_data: Bool
        let reason: String
        /// Seconds since 1970.
        let expires_at: Int?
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
        var summary: String?
        var sidebar: String?
        var nsfw: Bool?
        var posting_restricted_to_mods: Bool?
        var visibility: String?
    }

    struct PostReport: Decodable {
        let id: Int
        let reason: String
        let resolved: Bool
        let published_at: Date
        let original_post_name: String?
        let original_post_url: String?
        let original_post_body: String?
    }
    struct CommentReport: Decodable {
        let id: Int
        let reason: String
        let resolved: Bool
        let published_at: Date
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

        var model: Report {
            let view = PostView(
                post: post, creator: post_creator, community: community, image_details: nil, post_actions: nil,
                community_actions: nil, person_actions: nil, creator_is_admin: creator_is_admin,
                creator_is_moderator: creator_is_moderator,
                creator_banned_from_community: creator_banned_from_community, tags: nil)
            return Report(
                reportID: post_report.id, subject: .post(view.model), community: community.model,
                reason: post_report.reason, published: post_report.published_at, reporter: creator.model,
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

        var model: Report {
            let view = CommentView(
                comment: comment, creator: comment_creator, post: post, community: community,
                comment_actions: nil, person_actions: nil, creator_is_admin: creator_is_admin,
                creator_is_moderator: creator_is_moderator,
                creator_banned_from_community: creator_banned_from_community)
            return Report(
                reportID: comment_report.id, subject: .comment(view.model), community: community.model,
                reason: comment_report.reason, published: comment_report.published_at, reporter: creator.model,
                isResolved: comment_report.resolved, resolver: resolver?.model,
                originalText: comment_report.original_comment_text ?? "")
        }
    }
    /// Reports come as one list. Those about messages and whole communities are for admins,
    /// and left out here.
    struct AnyReportView: Decodable {
        enum Keys: String, CodingKey { case type_ }
        let model: Report?

        init(from decoder: any Decoder) throws {
            switch try decoder.container(keyedBy: Keys.self).decode(String.self, forKey: .type_) {
            case "post": model = try PostReportView(from: decoder).model
            case "comment": model = try CommentReportView(from: decoder).model
            default: model = nil
            }
        }
    }
    struct ModerationCountsResponse: Decodable {
        let report_count: Int?
        let pending_follow_count: Int?
        let registration_application_count: Int?
    }
    struct VoteView: Decodable {
        let creator: Person
        let creator_banned_from_community: Bool?
        let is_upvote: Bool

        var model: VoteRecord {
            var voter = creator.model
            voter.isBannedFromCommunity = creator_banned_from_community ?? false
            return VoteRecord(voter: voter, isUpvote: is_upvote)
        }
    }
    struct LockCommentBody: Encodable { let comment_id: Int; let locked: Bool; let reason: String }
    struct PostWarningBody: Encodable { let post_id: Int; let reason: String }
    struct CommentWarningBody: Encodable { let comment_id: Int; let reason: String }
    struct ModEditPostBody: Encodable { let post_id: Int; let nsfw: Bool; let tags: [Int] }
    struct CreateTagBody: Encodable {
        let community_id: Int
        let name: String
        let display_name: String?
        let summary: String?
        let color: String
    }
    /// An empty text clears that field.
    struct EditTagBody: Encodable {
        let tag_id: Int
        let display_name: String
        let summary: String
        let color: String
    }
    struct DeleteTagBody: Encodable { let tag_id: Int; let delete: Bool }
    struct PendingFollowerView: Decodable {
        let person: Person
        let community: Community
        let is_new_instance: Bool?
        let follow_state: String?

        var model: PendingFollower {
            let state: PendingFollower.State = switch follow_state {
            case "accepted": .approved
            case "denied": .denied
            default: .waiting
            }
            return PendingFollower(
                person: person.model, community: community.model, state: state,
                isNewInstance: is_new_instance ?? false)
        }
    }
    struct ApproveFollowerBody: Encodable { let community_id: Int; let follower_id: Int; let approve: Bool }
    struct CommunityReportBody: Encodable { let community_id: Int; let reason: String }
    struct NewCommunityResponse: Decodable {
        struct View: Decodable { let community: Community }
        let community_view: View
    }
}

extension LemmyV4Client {
    public func remove(postID: Int, _ removed: Bool, reason: String) async throws -> Post {
        try requireSignIn()
        let response: V4.PostResponse = try await http.send(
            .post, "post/remove", body: V4.RemovePostBody(post_id: postID, removed: removed, reason: reason))
        return response.post_view.model
    }

    public func remove(commentID: Int, _ removed: Bool, reason: String) async throws -> Comment {
        try requireSignIn()
        let response: V4.CommentResponse = try await http.send(
            .post, "comment/remove", body: V4.RemoveCommentBody(comment_id: commentID, removed: removed, reason: reason))
        return response.comment_view.model
    }

    public func lock(postID: Int, _ locked: Bool) async throws -> Post {
        try requireSignIn()
        let response: V4.PostResponse = try await http.send(
            .post, "post/lock", body: V4.LockPostBody(post_id: postID, locked: locked, reason: ""))
        return response.post_view.model
    }

    public func pin(postID: Int, _ pinned: Bool, in place: PinPlace) async throws -> Post {
        try requireSignIn()
        let type = place == .community ? "community" : "local"
        let response: V4.PostResponse = try await http.send(
            .post, "post/feature", body: V4.FeaturePostBody(post_id: postID, featured: pinned, feature_type: type))
        return response.post_view.model
    }

    public func distinguish(commentID: Int, _ distinguished: Bool) async throws -> Comment {
        try requireSignIn()
        let response: V4.CommentResponse = try await http.send(
            .post, "comment/distinguish", body: V4.DistinguishCommentBody(comment_id: commentID, distinguished: distinguished))
        return response.comment_view.model
    }

    public func setBan(_ ban: CommunityBan) async throws {
        try requireSignIn()
        let body = V4.BanFromCommunityBody(
            community_id: ban.communityID, person_id: ban.personID, ban: ban.isBanned,
            remove_or_restore_data: ban.includesContent, reason: ban.reason,
            expires_at: ban.isBanned ? ban.expires.map { Int($0.timeIntervalSince1970) } : nil)
        let _: IgnoredResponse = try await http.send(.post, "community/ban_user", body: body)
    }

    public func setModerator(personID: Int, communityID: Int, _ added: Bool) async throws -> [Person] {
        try requireSignIn()
        let response: V4.ModeratorsResponse = try await http.send(
            .post, "community/mod", body: V4.AddModBody(community_id: communityID, person_id: personID, added: added))
        return response.moderators.map(\.moderator.model)
    }

    public func transferCommunity(id: Int, to personID: Int) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(
            .post, "community/transfer", body: V4.TransferCommunityBody(community_id: id, person_id: personID))
    }

    public func reports(communityID: Int?, unresolvedOnly: Bool, cursor: String?) async throws -> Page<Report> {
        try requireSignIn()
        var items: [URLQueryItem] = []
        items.add("type_", "all")
        items.add("community_id", communityID)
        items.add("unresolved_only", unresolvedOnly)
        // Without this, admins see only some of the reports their moderators see.
        items.add("show_community_rule_violations", true)
        items.add("page_cursor", cursor)
        items.add("limit", PageNumber.size)
        let response: V4.Paged<V4.AnyReportView> = try await http.get("report/list", query: items)
        return Page(items: response.items.compactMap(\.model), nextCursor: response.items.isEmpty ? nil : response.next_page)
    }

    public func moderationCounts(asAdmin: Bool) async throws -> ModerationCounts {
        guard isAuthenticated else { return ModerationCounts() }
        let response: V4.ModerationCountsResponse = try await http.get("account/unread_counts")
        return ModerationCounts(
            reports: response.report_count ?? 0, pendingFollowers: response.pending_follow_count ?? 0,
            applications: asAdmin ? response.registration_application_count ?? 0 : 0)
    }

    public func resolve(_ report: Report, _ resolved: Bool) async throws {
        try requireSignIn()
        let path = switch report.subject {
        case .post: "post/report/resolve"
        case .comment: "comment/report/resolve"
        }
        let _: IgnoredResponse = try await http.send(
            .put, path, body: V4.ResolveReportBody(report_id: report.reportID, resolved: resolved))
    }

    public func createCommunity(_ draft: CommunityDraft) async throws -> Community {
        try requireSignIn()
        let body = V4.CommunityBody(
            name: draft.name, title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
            summary: draft.summary.nilIfBlank, sidebar: draft.sidebar.nilIfBlank, nsfw: draft.isNSFW,
            posting_restricted_to_mods: draft.postingRestrictedToMods, visibility: draft.visibility.rawValue)
        let response: V4.NewCommunityResponse = try await http.send(.post, "community", body: body)
        return response.community_view.community.model
    }

    public func editCommunity(id: Int, _ new: CommunityDraft, from old: CommunityDraft) async throws {
        try requireSignIn()
        var body = V4.CommunityBody(community_id: id)
        if new.title != old.title { body.title = new.title.trimmingCharacters(in: .whitespacesAndNewlines) }
        // An empty text clears the field.
        if new.summary != old.summary { body.summary = new.summary }
        if new.sidebar != old.sidebar { body.sidebar = new.sidebar }
        if new.isNSFW != old.isNSFW { body.nsfw = new.isNSFW }
        if new.postingRestrictedToMods != old.postingRestrictedToMods {
            body.posting_restricted_to_mods = new.postingRestrictedToMods
        }
        if new.visibility != old.visibility { body.visibility = new.visibility.rawValue }
        let _: IgnoredResponse = try await http.send(.put, "community", body: body)
    }

    public func deleteCommunity(id: Int, _ deleted: Bool) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(
            .delete, "community", body: V4.DeleteCommunityBody(community_id: id, deleted: deleted))
    }

    public func setCommunityImage(
        _ kind: CommunityImageKind, communityID: Int, data: Data, filename: String, mimeType: String
    ) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.upload(
            to: imageURL(kind, communityID: communityID), field: "images[]",
            filename: filename, mimeType: mimeType, data: data)
    }

    public func removeCommunityImage(_ kind: CommunityImageKind, communityID: Int) async throws {
        try requireSignIn()
        try await http.callWithoutBody(.delete, url: imageURL(kind, communityID: communityID))
    }

    public func votes(postID: Int, cursor: String?) async throws -> Page<VoteRecord> {
        try requireSignIn()
        return try await votes(at: "post/like/list", key: "post_id", id: postID, cursor: cursor)
    }

    public func votes(commentID: Int, cursor: String?) async throws -> Page<VoteRecord> {
        try requireSignIn()
        return try await votes(at: "comment/like/list", key: "comment_id", id: commentID, cursor: cursor)
    }

    private func votes(at path: String, key: String, id: Int, cursor: String?) async throws -> Page<VoteRecord> {
        var items: [URLQueryItem] = []
        items.add(key, id)
        items.add("page_cursor", cursor)
        items.add("limit", PageNumber.size)
        let response: V4.Paged<V4.VoteView> = try await http.get(path, query: items)
        return Page(items: response.items.map(\.model), nextCursor: response.items.isEmpty ? nil : response.next_page)
    }

    public func lock(commentID: Int, _ locked: Bool, reason: String) async throws -> Comment {
        try requireSignIn()
        let response: V4.CommentResponse = try await http.send(
            .post, "comment/lock", body: V4.LockCommentBody(comment_id: commentID, locked: locked, reason: reason))
        return response.comment_view.model
    }

    public func warn(postID: Int, reason: String) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(.post, "post/warn", body: V4.PostWarningBody(post_id: postID, reason: reason))
    }

    public func warn(commentID: Int, reason: String) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(
            .post, "comment/warn", body: V4.CommentWarningBody(comment_id: commentID, reason: reason))
    }

    public func moderatorEdit(postID: Int, isNSFW: Bool, tagIDs: [Int]) async throws -> Post {
        try requireSignIn()
        let response: V4.PostResponse = try await http.send(
            .put, "post/mod_edit", body: V4.ModEditPostBody(post_id: postID, nsfw: isNSFW, tags: tagIDs))
        return response.post_view.model
    }

    public func createTag(communityID: Int, _ draft: TagDraft) async throws -> PostTag {
        try requireSignIn()
        let body = V4.CreateTagBody(
            community_id: communityID, name: draft.name, display_name: draft.displayName.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank,
            summary: draft.summary.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank, color: draft.colorValue)
        let tag: V4.Tag = try await http.send(.post, "community/tag", body: body)
        return tag.model
    }

    public func editTag(id: Int, _ draft: TagDraft) async throws -> PostTag {
        try requireSignIn()
        let body = V4.EditTagBody(
            tag_id: id, display_name: draft.displayName.trimmingCharacters(in: .whitespacesAndNewlines), summary: draft.summary.trimmingCharacters(in: .whitespacesAndNewlines), color: draft.colorValue)
        let tag: V4.Tag = try await http.send(.put, "community/tag", body: body)
        return tag.model
    }

    public func deleteTag(id: Int, _ deleted: Bool) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(.delete, "community/tag", body: V4.DeleteTagBody(tag_id: id, delete: deleted))
    }

    public func pendingFollowers(waitingOnly: Bool, cursor: String?) async throws -> Page<PendingFollower> {
        try requireSignIn()
        var items: [URLQueryItem] = []
        items.add("unread_only", waitingOnly)
        items.add("page_cursor", cursor)
        items.add("limit", PageNumber.size)
        let response: V4.Paged<V4.PendingFollowerView> = try await http.get("community/pending_follows/list", query: items)
        return Page(items: response.items.map(\.model), nextCursor: response.items.isEmpty ? nil : response.next_page)
    }

    public func approve(followerID: Int, communityID: Int, _ approved: Bool) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(
            .post, "community/pending_follows/approve",
            body: V4.ApproveFollowerBody(community_id: communityID, follower_id: followerID, approve: approved))
    }

    public func report(communityID: Int, reason: String) async throws {
        try requireSignIn()
        let _: IgnoredResponse = try await http.send(
            .post, "community/report", body: V4.CommunityReportBody(community_id: communityID, reason: reason))
    }

    private func imageURL(_ kind: CommunityImageKind, communityID: Int) -> URL {
        http.apiBase.appending(path: "community/\(kind.rawValue)")
            .appending(queryItems: [URLQueryItem(name: "id", value: "\(communityID)")])
    }
}
