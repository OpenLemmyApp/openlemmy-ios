import Foundation

// Lemmy 0.19 has no private notes, notification settings or invites. The app hides them
// there (see `hasPersonNotes` and its neighbours).

extension LemmyV3Client {
    public func setNote(_ note: String, personID: Int) async throws -> String? { throw LemmyError.unsupported }
    public func setNotifications(_ mode: PostNotifications, postID: Int) async throws { throw LemmyError.unsupported }
    public func setNotifications(_ mode: CommunityNotifications, communityID: Int) async throws { throw LemmyError.unsupported }
    public func invites(cursor: String?) async throws -> Page<Invite> { throw LemmyError.unsupported }
    public func createInvite(maxUses: Int?, expires: Date?) async throws -> Invite { throw LemmyError.unsupported }
    public func revokeInvite(_ token: String) async throws { throw LemmyError.unsupported }
}
