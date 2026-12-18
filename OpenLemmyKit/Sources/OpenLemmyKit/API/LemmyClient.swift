import Foundation

/// What the app can ask of a Lemmy instance, whichever API version it speaks.
///
/// `LemmyV3Client` and `LemmyV4Client` implement this. A PieFed adapter could be added
/// the same way later.
public protocol LemmyClient: Sendable {
    var host: String { get }
    var apiVersion: APIVersion { get }
    var isAuthenticated: Bool { get }

    /// A copy of this client that sends the given login token.
    func authenticated(with token: String?) -> Self

    // Instance and account
    func instanceInfo() async throws -> InstanceInfo
    func myUser() async throws -> MyUser?
    func login(username: String, password: String, totp: String?) async throws -> LoginResult
    /// A new trip to one of `InstanceInfo.oauthProviders` (Lemmy 1.0 and later).
    func startOAuth(with provider: OAuthProvider) throws -> OAuthAttempt
    /// Signs in, or makes an account, with the code the sign-in service sent back.
    func signIn(with oauth: OAuthSignIn) async throws -> LoginResult
    /// The letters to type over when signing up. Nil when the instance does not ask for any.
    func captcha() async throws -> Captcha?
    /// Makes an account. The result has a token when the account can be used at once.
    func signUp(_ form: SignUpForm) async throws -> LoginResult
    /// True only when the instance is sure somebody has this name.
    func isUsernameTaken(_ username: String) async -> Bool
    /// Lemmy 1.0 and later. Says nothing about whether the address is known.
    func resendVerificationEmail(to email: String) async throws
    /// Asks the instance to email a reset link. Lemmy 1.0 never says whether the address is known.
    func requestPasswordReset(email: String) async throws
    /// Sets a new password with the code from that email, and ends every login of the account.
    /// The code is used up even when the instance refuses the password.
    func resetPassword(code: String, to new: String) async throws
    func logout() async throws
    func deleteAccount(password: String, deleteContent: Bool) async throws
    /// Changes the password. The instance then ends every login of this account, this one
    /// too, and returns the token of a new one. Store it, or the user is signed out.
    func changePassword(from old: String, to new: String) async throws -> String?
    /// Makes a new two-factor key. Nothing is on until `setTwoFactor` gets a code made with it.
    func startTwoFactorSetup() async throws -> TwoFactorSetup
    /// Turns two-factor on or off; both need a current code. Returns what it is now.
    func setTwoFactor(_ enabled: Bool, code: String) async throws -> Bool
    /// Apps and browsers signed in to this account, newest first. Lemmy can't end a single one.
    func logins() async throws -> [LoginSession]

    // Reading
    func posts(_ query: PostQuery) async throws -> Page<Post>
    func post(id: Int) async throws -> Post
    func comments(_ query: CommentQuery) async throws -> [Comment]

    // Interaction
    func vote(postID: Int, _ vote: Vote) async throws -> Post
    func vote(commentID: Int, _ vote: Vote) async throws -> Comment
    func save(postID: Int, _ save: Bool) async throws -> Post
    func save(commentID: Int, _ save: Bool) async throws -> Comment
    func createComment(postID: Int, parentID: Int?, content: String) async throws -> Comment
    func follow(communityID: Int, _ follow: Bool) async throws

    // Writing
    func createPost(_ draft: PostDraft) async throws -> Post
    func editPost(id: Int, _ draft: PostDraft) async throws -> Post
    func deletePost(id: Int, _ deleted: Bool) async throws -> Post
    func editComment(id: Int, content: String) async throws -> Comment
    func deleteComment(id: Int, _ deleted: Bool) async throws -> Comment
    /// Uploads an image to the instance.
    func uploadImage(_ data: Data, filename: String, mimeType: String) async throws -> UploadedImage
    /// Removes an upload from the instance for good. Posts that show it keep a broken image.
    func deleteImage(_ image: UploadedImage) async throws
    /// A page of your uploads. The screen uses `allUploads`, which says why.
    func uploads(cursor: String?) async throws -> Page<Upload>
    func searchCommunities(_ term: String, limit: Int) async throws -> [Community]
    func searchPosts(_ term: String, limit: Int) async throws -> [Post]
    /// Posts matching the term inside one community.
    func searchPosts(_ term: String, communityID: Int, limit: Int) async throws -> [Post]
    /// The community page: description, numbers, moderators, and the viewer's standing.
    func community(id: Int) async throws -> CommunityDetails
    /// The community directory, a page at a time.
    func communities(_ query: CommunityListQuery) async throws -> Page<CommunityListItem>
    /// People by name. For an address (`@name@host`) the person is put first, and fetched
    /// from their instance if this one has not seen them yet (that needs sign-in).
    func searchPeople(_ term: String, limit: Int) async throws -> [Person]

    // Discovery
    /// Posts, comments, communities and people. An address or Lemmy link in the term is
    /// also looked up, and comes back as `resolved`.
    func search(_ query: SearchQuery) async throws -> SearchResults
    /// What a Lemmy link or address (`!name@host`, `@name@host`, `https://host/post/1`) is,
    /// fetched from its instance if this one has not seen it yet.
    func resolve(_ address: String) async throws -> ResolvedObject
    func comment(id: Int) async throws -> Comment
    /// A community picked at random. API v3 has no such call, so it picks from the directory.
    func randomCommunity(showNSFW: Bool) async throws -> Community
    /// The title, description and image of a web page, for the preview while writing a post.
    func linkMetadata(for url: URL) async throws -> LinkMetadata
    /// Hidden posts are left out of every feed.
    func hide(postID: Int, _ hide: Bool) async throws
    func markRead(postIDs: [Int], _ read: Bool) async throws
    /// Posts you hid. Lemmy 1.0 and later.
    func hiddenPosts(cursor: String?) async throws -> Page<Post>
    /// Posts you have read. Lemmy 1.0 and later.
    func readPosts(cursor: String?) async throws -> Page<Post>
    func votedPosts(_ filter: VoteFilter, cursor: String?) async throws -> Page<Post>
    func votedComments(_ filter: VoteFilter, cursor: String?) async throws -> Page<Comment>
    /// The user directory. Lemmy 1.0 and later.
    func people(_ query: PeopleQuery) async throws -> Page<PersonSummary>
    /// Other instances this one knows. `domain` filters by name.
    func knownInstances(_ kind: FederationKind, domain: String?, cursor: String?) async throws -> Page<KnownInstance>
    func modlog(_ query: ModlogQuery) async throws -> Page<ModlogEntry>
    func customEmojis() async throws -> [CustomEmoji]
    /// Lemmy 1.0 and later.
    func multiCommunities(_ query: MultiCommunityQuery) async throws -> Page<MultiCommunity>
    func multiCommunity(id: Int) async throws -> MultiCommunityDetails
    func follow(multiCommunityID: Int, _ follow: Bool) async throws

    // Profiles
    func personProfile(id: Int) async throws -> PersonProfile
    func personPosts(id: Int, cursor: String?) async throws -> Page<Post>
    func personComments(id: Int, cursor: String?) async throws -> Page<Comment>
    func savedPosts(cursor: String?) async throws -> Page<Post>
    func savedComments(cursor: String?) async throws -> Page<Comment>
    /// Changes the signed-in user's display name and bio. An empty string clears the field.
    func saveProfile(displayName: String, bio: String) async throws
    /// Your settings stored on the instance, and the languages you can choose from.
    func accountSettings() async throws -> AccountSettingsInfo
    /// Saves what differs between `old` and `new`, and nothing else.
    func saveAccountSettings(_ new: AccountSettings, from old: AccountSettings) async throws
    /// A copy of the profile, settings, follows, saved items and blocks. Instances limit this
    /// and `importSettings` together, usually to one a day.
    func exportSettings() async throws -> SettingsBackup
    /// Adds what is in the backup to this account; nothing is unfollowed or unblocked. The
    /// instance works through the lists after it has answered, and never says what failed.
    func importSettings(_ backup: SettingsBackup, parts: Set<SettingsBackup.Part>) async throws
    func setProfileImage(_ kind: ProfileImageKind, data: Data, filename: String, mimeType: String) async throws
    func removeProfileImage(_ kind: ProfileImageKind) async throws

    // Lemmy 1.0 and later
    /// Saves your private note about a person; an empty one deletes it. Returns the note as
    /// the instance saved it.
    func setNote(_ note: String, personID: Int) async throws -> String?
    func setNotifications(_ mode: PostNotifications, postID: Int) async throws
    func setNotifications(_ mode: CommunityNotifications, communityID: Int) async throws
    /// Invites you made that are not used up. Expired ones stay until you delete them.
    func invites(cursor: String?) async throws -> Page<Invite>
    func createInvite(maxUses: Int?, expires: Date?) async throws -> Invite
    func revokeInvite(_ token: String) async throws

    // Moderating. The instance refuses these unless you moderate the community or are an admin.
    /// The reason is public: it goes into the moderation log.
    func remove(postID: Int, _ removed: Bool, reason: String) async throws -> Post
    func remove(commentID: Int, _ removed: Bool, reason: String) async throws -> Comment
    func lock(postID: Int, _ locked: Bool) async throws -> Post
    func pin(postID: Int, _ pinned: Bool, in place: PinPlace) async throws -> Post
    /// Marks your own comment as written as a moderator.
    func distinguish(commentID: Int, _ distinguished: Bool) async throws -> Comment
    func setBan(_ ban: CommunityBan) async throws
    /// Returns the moderators as they are now, the highest first.
    func setModerator(personID: Int, communityID: Int, _ added: Bool) async throws -> [Person]
    /// Makes another moderator the highest one. Only the highest one (or an admin) can.
    func transferCommunity(id: Int, to personID: Int) async throws
    /// Reports from every community you moderate, or from one.
    func reports(communityID: Int?, unresolvedOnly: Bool, cursor: String?) async throws -> Page<Report>
    /// Reports and join requests waiting for you; for an admin also sign-up applications.
    func moderationCounts(asAdmin: Bool) async throws -> ModerationCounts
    func resolve(_ report: Report, _ resolved: Bool) async throws
    func createCommunity(_ draft: CommunityDraft) async throws -> Community
    /// Saves what differs between `old` and `new`, and nothing else.
    func editCommunity(id: Int, _ new: CommunityDraft, from old: CommunityDraft) async throws
    func deleteCommunity(id: Int, _ deleted: Bool) async throws
    func setCommunityImage(
        _ kind: CommunityImageKind, communityID: Int, data: Data, filename: String, mimeType: String) async throws
    func removeCommunityImage(_ kind: CommunityImageKind, communityID: Int) async throws
    /// Who voted, newest first. Moderators of the community and admins only.
    func votes(postID: Int, cursor: String?) async throws -> Page<VoteRecord>
    func votes(commentID: Int, cursor: String?) async throws -> Page<VoteRecord>

    // Moderating on Lemmy 1.0; older versions throw `LemmyError.unsupported`.
    /// Locks the comment and every reply under it.
    func lock(commentID: Int, _ locked: Bool, reason: String) async throws -> Comment
    /// Sends the author a warning. It goes into the moderation log.
    func warn(postID: Int, reason: String) async throws
    func warn(commentID: Int, reason: String) async throws
    /// Changes another person's post: its NSFW mark and its tags.
    func moderatorEdit(postID: Int, isNSFW: Bool, tagIDs: [Int]) async throws -> Post
    func createTag(communityID: Int, _ draft: TagDraft) async throws -> PostTag
    func editTag(id: Int, _ draft: TagDraft) async throws -> PostTag
    func deleteTag(id: Int, _ deleted: Bool) async throws
    /// People asking to join the private communities you moderate.
    func pendingFollowers(waitingOnly: Bool, cursor: String?) async throws -> Page<PendingFollower>
    func approve(followerID: Int, communityID: Int, _ approved: Bool) async throws

    // Inbox
    /// Replies, mentions and private messages, newest first.
    func inbox(_ filter: InboxFilter, unreadOnly: Bool, cursor: String?) async throws -> Page<InboxItem>
    /// Private messages between you and one person, both directions.
    func conversation(with personID: Int, cursor: String?) async throws -> Page<InboxItem>
    func unreadCounts() async throws -> UnreadCounts
    func markRead(_ key: InboxReadKey, _ read: Bool) async throws
    func markAllRead() async throws
    func sendMessage(to personID: Int, content: String) async throws -> PrivateMessage
    func editMessage(id: Int, content: String) async throws -> PrivateMessage
    func deleteMessage(id: Int, _ deleted: Bool) async throws -> PrivateMessage

    // Safety: required by App Store guideline 1.2 for apps with user content
    func block(personID: Int, _ block: Bool) async throws
    func block(communityID: Int, _ block: Bool) async throws
    /// Blocks a whole instance; see `BlockedInstance` for what that hides. On Lemmy 1.0 this
    /// takes two requests, so after a failure read `myUser()` to learn what is blocked now.
    func block(instanceID: Int, _ block: Bool) async throws
    func report(postID: Int, reason: String) async throws
    func report(commentID: Int, reason: String) async throws
    func report(messageID: Int, reason: String) async throws
    /// Reports a whole community to the admins (Lemmy 1.0 and later).
    func report(communityID: Int, reason: String) async throws

    // Running an instance. The instance refuses these unless you are one of its admins.
    func registrationApplications(waitingOnly: Bool, cursor: String?) async throws -> Page<RegistrationApplication>
    /// The reason for a denial is emailed to them, when they gave an address.
    func decide(applicationID: Int, approve: Bool, denyReason: String?) async throws -> RegistrationApplication
    /// Bans someone from the whole instance: they can't post, comment, vote or sign in here.
    func setInstanceBan(_ ban: InstanceBan) async throws
    /// People banned from this instance. On Lemmy 1.0 only its own users are listed.
    func bannedPeople(cursor: String?) async throws -> Page<BannedPerson>
    /// Deletes for good, with everything under it. There is no undo; the reason goes into the
    /// moderation log.
    func purge(_ target: PurgeTarget, reason: String) async throws
    /// Reports about private messages, and on Lemmy 1.0 about whole communities.
    func adminReports(about kind: AdminReport.Kind, unresolvedOnly: Bool, cursor: String?) async throws -> Page<AdminReport>
    func resolve(_ report: AdminReport, _ resolved: Bool) async throws
    /// Takes a community down, or brings it back. The reason goes into the moderation log.
    func remove(communityID: Int, _ removed: Bool, reason: String) async throws

    // MARK: Instance settings (admins)

    func siteSettings() async throws -> SiteSettings
    /// Sends only what changed since `old`.
    func save(_ settings: SiteSettings, from old: SiteSettings) async throws
    func setSiteImage(_ kind: SiteImageKind, data: Data, filename: String, mimeType: String) async throws
    func removeSiteImage(_ kind: SiteImageKind) async throws
    func taglines() async throws -> [Tagline]
    func addTagline(_ content: String) async throws
    func editTagline(id: Int, content: String) async throws
    func deleteTagline(id: Int) async throws

    // MARK: Federation, admins and media (admins)

    /// Blocks another instance for everybody here, or lifts the block. `expires` is
    /// Lemmy 1.0 only; 0.19 blocks until lifted.
    func setInstanceBlocked(_ domain: String, _ blocked: Bool, reason: String, expires: Date?) async throws
    /// Puts an instance on the allow list, or takes it off. Once the list has any entry,
    /// this instance federates only with the instances on it.
    func setInstanceAllowed(_ domain: String, _ allowed: Bool, reason: String) async throws
    func admins() async throws -> [Person]
    /// Makes somebody with an account here an admin, or takes that away.
    func setAdmin(personID: Int, _ added: Bool) async throws
    /// Every image uploaded to this instance, newest first.
    func allMedia(cursor: String?) async throws -> Page<InstanceMedia>
    func deleteMedia(_ media: InstanceMedia) async throws
    func createEmoji(_ draft: CustomEmojiDraft) async throws -> CustomEmoji
    func editEmoji(id: Int, _ draft: CustomEmojiDraft) async throws -> CustomEmoji
    func deleteEmoji(id: Int) async throws
}

extension LemmyClient {
    public func moderationCounts() async throws -> ModerationCounts { try await moderationCounts(asAdmin: false) }
}
