import Foundation

// Private notes, notification settings and invites: new in Lemmy 1.0.

extension V4 {
    struct PersonActions: Decodable {
        let note: String?
    }

    struct NotePersonBody: Encodable {
        let person_id: Int
        /// Empty deletes the note.
        let note: String
    }
    struct NotePersonResponse: Decodable {
        struct View: Decodable { let person_actions: PersonActions? }
        let person_view: View
    }

    struct PostNotificationsBody: Encodable {
        let post_id: Int
        let mode: PostNotifications
    }
    struct CommunityNotificationsBody: Encodable {
        let community_id: Int
        let mode: CommunityNotifications
    }

    struct InviteItem: Decodable {
        let token: String
        let max_uses: Int?
        let uses_count: Int
        let expires_at: Date?
        let published_at: Date

        var model: Invite {
            Invite(token: token, maxUses: max_uses, uses: uses_count, expires: expires_at, created: published_at)
        }
    }
    struct CreateInviteBody: Encodable {
        let max_uses: Int?
        let expires_at: String?
    }
    struct CreateInviteResponse: Decodable { let invite: InviteItem }
    struct RevokeInviteBody: Encodable { let token: String }
}

extension LemmyV4Client {
    public func setNote(_ note: String, personID: Int) async throws -> String? {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let response: V4.NotePersonResponse = try await http.send(
            .post, "person/note", body: V4.NotePersonBody(person_id: personID, note: trimmed))
        return response.person_view.person_actions?.note.nilIfBlank
    }

    public func setNotifications(_ mode: PostNotifications, postID: Int) async throws {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let _: IgnoredResponse = try await http.send(
            .put, "post/notifications", body: V4.PostNotificationsBody(post_id: postID, mode: mode))
    }

    public func setNotifications(_ mode: CommunityNotifications, communityID: Int) async throws {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let _: IgnoredResponse = try await http.send(
            .put, "community/notifications",
            body: V4.CommunityNotificationsBody(community_id: communityID, mode: mode))
    }

    public func invites(cursor: String?) async throws -> Page<Invite> {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        var items: [URLQueryItem] = []
        items.add("page_cursor", cursor)
        items.add("limit", 50)
        let response: V4.Paged<V4.InviteItem> = try await http.get("account/invite/list", query: items)
        return Page(items: response.items.map(\.model), nextCursor: response.items.isEmpty ? nil : response.next_page)
    }

    public func createInvite(maxUses: Int?, expires: Date?) async throws -> Invite {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let response: V4.CreateInviteResponse = try await http.send(
            .post, "account/invite",
            body: V4.CreateInviteBody(max_uses: maxUses, expires_at: expires?.formatted(.iso8601)))
        return response.invite.model
    }

    public func revokeInvite(_ token: String) async throws {
        guard isAuthenticated else { throw LemmyError.notLoggedIn }
        let _: IgnoredResponse = try await http.send(
            .delete, "account/invite", body: V4.RevokeInviteBody(token: token))
    }
}
