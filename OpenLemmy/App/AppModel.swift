import Foundation
import Observation
import OpenLemmyKit

/// App-wide state: saved accounts, the active one, and a client for it.
@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable {
        case launching
        case onboarding
        case ready
    }

    enum LoginOutcome: Equatable {
        case signedIn
        /// The instance needs the user to verify email or wait for approval first.
        case pending(String)
    }

    private(set) var phase: Phase = .launching
    private(set) var accounts: AccountList
    private(set) var client: (any LemmyClient)?
    private(set) var instance: InstanceInfo?
    private(set) var me: MyUser?

    /// Replaced whenever the network changes (Tor on or off), with its old session cancelled.
    private(set) var connector: LemmyConnector
    /// Changes whenever the app switches network, so screens reload through the new route.
    private(set) var networkID = 0
    let tor: TorModel
    /// Posts and comments started and not sent, per account.
    let drafts = DraftStore.standard()
    private let tokens: any TokenStore
    private let defaults: UserDefaults

    init(
        tokens: any TokenStore = KeychainTokenStore(),
        defaults: UserDefaults = .standard
    ) {
        let tor = TorModel(defaults: defaults)
        self.tor = tor
        // With Tor on, nothing goes out until Tor is connected.
        self.connector = LemmyConnector(network: tor.network)
        // Pictures take the same way out as the API.
        ImagePipeline.configure(tor.network)
        VideoStore.configure(tor.network)
        RedGifs.configure(tor.network)
        OpenMeteo.configure(tor.network)
        ProjectDocuments.configure(tor.network)
        self.tokens = tokens
        self.defaults = defaults
        self.accounts = AccountList.load(from: defaults)
        self.nsfwPrefsByAccount = NSFWPrefs.load(from: defaults)
        FeedModel.nsfwPolicySource = { [weak self] in self?.nsfw ?? .signedOut }
        tor.onNetworkChange = { [weak self] network in self?.networkChanged(to: network) }
        forgetRemovedAccounts()
    }

    /// Deletes logins and kept messages of accounts that are no longer on this phone: left
    /// by an older version, or by an app that was closed while signing out. Does nothing
    /// when the list of accounts is empty, so a list that couldn't be read costs no logins.
    private func forgetRemovedAccounts() {
        let ids = accounts.accounts.map(\.id)
        guard !ids.isEmpty else { return }
        for id in tokens.storedAccountIDs() where !ids.contains(id) {
            try? tokens.setToken(nil, for: id)
        }
        ChatArchive.removeAll(except: ids)
    }

    var activeAccount: Account? { accounts.active }

    /// Changes whenever the feed should start over.
    var sessionID: String { activeAccount?.id ?? "none" }

    // MARK: Lifecycle

    func start() async {
        guard phase == .launching else { return }
        if tor.isEnabled, !tor.isReady {
            // The session starts once Tor is connected (see networkChanged).
            tor.connect()
            return
        }
        await startSession()
    }

    private func startSession() async {
        if let account = accounts.active {
            await activate(account)
        } else {
            phase = .onboarding
        }
    }

    // MARK: Network

    /// Every connection goes over the new network from here on; the old ones are cancelled.
    private func networkChanged(to network: NetworkConfiguration) {
        connector.invalidate()
        connector = LemmyConnector(network: network)
        ImagePipeline.configure(network)
        VideoStore.configure(network)
        RedGifs.configure(network)
        OpenMeteo.configure(network)
        ProjectDocuments.configure(network)
        if let account = activeAccount, client != nil {
            client = connector.client(host: account.host, apiVersion: account.apiVersion,
                                      token: tokens.token(for: account.id))
        }
        networkID += 1
        guard !network.isBlocked else { return }
        switch phase {
        case .launching: Task { await startSession() }
        case .ready: Task { await refreshSession() }
        case .onboarding: break
        }
    }

    func activate(_ account: Account) async {
        let token = tokens.token(for: account.id)
        client = connector.client(host: account.host, apiVersion: account.apiVersion, token: token)
        accounts.activeID = account.id
        accounts.save(to: defaults)
        instance = nil
        me = nil
        phase = .ready
        await refreshSession()
    }

    /// Re-reads the instance and the user. Also notices when an instance moved to Lemmy 1.0.
    func refreshSession() async {
        guard let account = activeAccount else { return }
        let token = tokens.token(for: account.id)
        do {
            let (fresh, info) = try await connector.connect(to: account.host, token: token)
            if fresh.apiVersion != account.apiVersion {
                var updated = account
                updated.apiVersion = fresh.apiVersion
                accounts.upsert(updated)
                accounts.save(to: defaults)
            }
            // The account may have changed while this was loading, or its token, when the
            // password was changed. Never go back to the old one.
            guard activeAccount?.id == account.id else { return }
            let current = tokens.token(for: account.id)
            let session = current == token ? fresh : fresh.authenticated(with: current)
            client = session
            instance = info
            let user = try await session.myUser()
            guard activeAccount?.id == account.id else { return }
            me = user
            if let me {
                var updated = accounts.active ?? account
                updated.displayName = me.person.displayName
                updated.avatarURL = me.person.avatarURL
                updated.personID = me.person.id
                accounts.upsert(updated)
                accounts.save(to: defaults)
            }
        } catch {
            // Keep the cached client; the feed shows its own error if the server is down.
        }
    }

    // MARK: Adding accounts

    func addGuest(host: String) async throws {
        let (client, info) = try await connector.connect(to: host)
        let account = Account(host: info.host, apiVersion: client.apiVersion)
        accounts.upsert(account)
        accounts.save(to: defaults)
        self.client = client
        self.instance = info
        self.me = nil
        phase = .ready
    }

    func login(host: String, username: String, password: String, totp: String?) async throws -> LoginOutcome {
        let (anonymous, info) = try await connector.connect(to: host)
        let result = try await anonymous.login(
            username: username.trimmingCharacters(in: .whitespaces),
            password: password,
            totp: totp
        )
        guard let token = result.token else {
            if result.verifyEmailSent {
                return .pending(String(localized: "Check your inbox and verify your email, then sign in again."))
            }
            if result.registrationCreated {
                return .pending(String(localized: "Your application was sent. You can sign in once an admin approves it."))
            }
            return .pending(String(localized: "The instance did not let you in yet. Try again later."))
        }

        let client = anonymous.authenticated(with: token)
        let me = try await client.myUser()
        try enter(client, info: info, me: me, username: username, token: token)
        return .signedIn
    }

    /// What the sign-in screen needs to offer "Sign in with …".
    func signInInfo(host: String) async throws -> InstanceInfo {
        try await connector.connect(to: host).info
    }

    func startOAuth(with provider: OAuthProvider, on info: InstanceInfo) throws -> OAuthAttempt {
        // The sign-in page is a web view, which doesn't go through Tor.
        guard !tor.isEnabled else { throw LemmyError.unsupported }
        return try connector.client(host: info.host, apiVersion: info.apiVersion, token: nil).startOAuth(with: provider)
    }

    func signIn(with oauth: OAuthSignIn, on info: InstanceInfo) async throws -> LoginOutcome {
        let anonymous = connector.client(host: info.host, apiVersion: info.apiVersion, token: nil)
        let result = try await anonymous.signIn(with: oauth)
        guard let token = result.token else {
            if result.verifyEmailSent {
                return .pending(String(localized: "Check your inbox and verify your email, then sign in again."))
            }
            if result.registrationCreated {
                return .pending(String(localized: "Your application was sent. You can sign in once an admin approves it."))
            }
            return .pending(String(localized: "The instance did not let you in yet. Try again later."))
        }
        let client = anonymous.authenticated(with: token)
        let me = try await client.myUser()
        try enter(client, info: info, me: me, username: me?.person.name ?? oauth.username ?? "", token: token)
        return .signedIn
    }

    enum SignUpOutcome: Equatable {
        case signedIn
        /// The account exists, but the instance wants one or both of these first.
        case waiting(verifyEmail: Bool, approval: Bool)
        /// The account exists, but this device could not keep its login.
        case signInAgain
    }

    /// Makes an account and, where the instance allows it, signs in to it at once.
    func signUp(on info: InstanceInfo, _ form: SignUpForm) async throws -> SignUpOutcome {
        let anonymous = connector.client(host: info.host, apiVersion: info.apiVersion, token: nil)
        let result = try await anonymous.signUp(form)
        guard let token = result.token else {
            return .waiting(verifyEmail: result.verifyEmailSent, approval: result.registrationCreated)
        }
        // From here on the account exists: nothing below may look like a failed sign-up.
        let client = anonymous.authenticated(with: token)
        let me = try? await client.myUser()
        do {
            try enter(client, info: info, me: me, username: form.username, token: token)
            return .signedIn
        } catch {
            return .signInAgain
        }
    }

    /// Stores a new login and switches to it.
    private func enter(
        _ client: any LemmyClient, info: InstanceInfo, me: MyUser?, username: String, token: String
    ) throws {
        let account = Account(
            host: info.host,
            username: me?.person.name ?? username,
            personID: me?.person.id,
            displayName: me?.person.displayName,
            avatarURL: me?.person.avatarURL,
            apiVersion: client.apiVersion
        )
        try tokens.setToken(token, for: account.id)
        accounts.upsert(account)
        accounts.save(to: defaults)
        self.client = client
        self.instance = info
        self.me = me
        phase = .ready
    }

    // MARK: Password

    enum PasswordOutcome: Equatable {
        case staysSignedIn
        /// The password changed, but the new login could not be kept on this device.
        case signInAgain
    }

    /// Changes the password and moves this device to the new login the instance returns.
    func changePassword(from old: String, to new: String) async throws -> PasswordOutcome {
        guard let account = activeAccount, let client else { throw LemmyError.notLoggedIn }
        guard let token = try await client.changePassword(from: old, to: new) else { return .signInAgain }
        // From here on the password has changed: a storage problem must not look like a failure.
        let stored = (try? tokens.setToken(token, for: account.id)) != nil
        if activeAccount?.id == account.id { self.client = client.authenticated(with: token) }
        return stored ? .staysSignedIn : .signInAgain
    }

    // MARK: Removing accounts

    func signOut(_ account: Account) async {
        // Also for an account that isn't active: Lemmy can't end a login later without its token.
        if let token = tokens.token(for: account.id) {
            let client = connector.client(host: account.host, apiVersion: account.apiVersion, token: token)
            // Pictures uploaded for drafts would be left on the instance with nothing pointing to them.
            for image in drafts.drafts(accountID: account.id).compactMap(\.image) {
                try? await client.deleteImage(image.uploaded)
            }
            try? await client.logout()
        }
        drafts.removeAll(accountID: account.id)
        try? tokens.setToken(nil, for: account.id)
        // Its messages, their key and the secret word for hidden chats.
        ChatArchive(accountID: account.id).remove()
        ErasedComments.forget(accountID: account.id, in: defaults)
        nsfwPrefsByAccount[account.id] = nil
        NSFWPrefs.save(nsfwPrefsByAccount, to: defaults)
        let wasActive = account.id == activeAccount?.id
        accounts.remove(id: account.id)
        accounts.save(to: defaults)
        if let next = accounts.active {
            if wasActive { await activate(next) }
        } else {
            client = nil
            instance = nil
            me = nil
            phase = .onboarding
        }
    }

    /// Deletes the account on the server, then forgets it here.
    func deleteActiveAccount(password: String, deleteContent: Bool) async throws {
        guard let account = activeAccount, let client else { throw LemmyError.notLoggedIn }
        try await client.deleteAccount(password: password, deleteContent: deleteContent)
        try? tokens.setToken(nil, for: account.id)
        ChatArchive(accountID: account.id).remove()
        nsfwPrefsByAccount[account.id] = nil
        NSFWPrefs.save(nsfwPrefsByAccount, to: defaults)
        accounts.remove(id: account.id)
        accounts.save(to: defaults)
        if let next = accounts.active {
            await activate(next)
        } else {
            self.client = nil
            instance = nil
            me = nil
            phase = .onboarding
        }
    }

    // MARK: Guests

    /// Shown when a guest tries to vote, save or comment.
    var isSignInPromptShown = false
    var isSignInSheetShown = false

    /// True when the active account can act. Otherwise asks the user to sign in.
    func requireSignIn() -> Bool {
        if client?.isAuthenticated == true { return true }
        isSignInPromptShown = true
        return false
    }

    // MARK: Report and block

    /// Posts from people, communities and instances you blocked stay out of every list, at once.
    /// So do NSFW posts unless the account shows them.
    func isHidden(_ post: Post) -> Bool { me?.hides(post) ?? false || hidesAsNSFW(post) }

    /// NSFW, and the account doesn't show that (nobody's does when signed out).
    func hidesAsNSFW(_ post: Post) -> Bool { post.needsNSFWGuard && nsfw.hides(post) }
    func hidesAsNSFW(_ community: Community) -> Bool { community.isNSFW && nsfw.hides(community) }

    /// Whether a block hides what this person writes: their own, or one of their instance.
    func isHidden(_ person: Person) -> Bool { me?.hides(person) ?? false }

    /// The instance to offer for blocking. Nil for the one you are on, which Lemmy won't
    /// block, and for one that is blocked already.
    func blockableInstance(id: Int?, host: String?) -> BlockedInstance? {
        guard let id, let host, let account = activeAccount,
              host.lowercased() != account.host.lowercased(),
              me?.blockedInstances.contains(where: { $0.id == id }) != true else { return nil }
        return BlockedInstance(id: id, host: host, on: account.apiVersion)
    }

    func isBlocked(_ person: Person) -> Bool {
        me?.blockedPersonIDs.contains(person.id) ?? false
    }

    /// Your person id. Known from the saved account before the session has loaded, so your
    /// own posts never offer "Report" or "Block" in the first seconds after launch.
    var myPersonID: Int? {
        guard let account = activeAccount, !account.isGuest else { return nil }
        return me?.person.id ?? account.personID
    }

    func isMe(_ person: Person) -> Bool {
        myPersonID == person.id
    }

    func block(_ person: Person) async throws {
        guard let client else { throw LemmyError.notLoggedIn }
        try await client.block(personID: person.id, true)
        if me?.blockedPersonIDs.contains(person.id) == false { me?.blockedPeople.append(person) }
    }

    func block(_ community: Community) async throws {
        guard let client else { throw LemmyError.notLoggedIn }
        try await client.block(communityID: community.id, true)
        if me?.blockedCommunityIDs.contains(community.id) == false { me?.blockedCommunities.append(community) }
        // Lemmy leaves a community when you block it.
        me?.follows.removeAll { $0.id == community.id }
    }

    /// Joins or leaves a community, and keeps the side menu's list in step.
    func follow(_ community: Community, _ follow: Bool) async throws {
        guard let client else { throw LemmyError.notLoggedIn }
        try await client.follow(communityID: community.id, follow)
        if follow {
            if me?.follows.contains(where: { $0.id == community.id }) == false { me?.follows.append(community) }
        } else {
            me?.follows.removeAll { $0.id == community.id }
        }
    }

    /// Lemmy joins a community on another instance by itself when you ask for all its posts.
    func joinedForNotifications(_ community: Community) {
        guard !community.isLocal, me?.follows.contains(where: { $0.id == community.id }) == false else { return }
        me?.follows.append(community)
    }

    func unblock(_ person: Person) async throws {
        guard let client else { throw LemmyError.notLoggedIn }
        try await client.block(personID: person.id, false)
        me?.blockedPeople.removeAll { $0.id == person.id }
    }

    func unblock(_ community: Community) async throws {
        guard let client else { throw LemmyError.notLoggedIn }
        try await client.block(communityID: community.id, false)
        me?.blockedCommunities.removeAll { $0.id == community.id }
    }

    func block(_ instance: BlockedInstance) async throws {
        try await setBlock(instance, true)
        me?.blockedInstances.removeAll { $0.id == instance.id }
        me?.blockedInstances.append(instance)
    }

    func unblock(_ instance: BlockedInstance) async throws {
        try await setBlock(instance, false)
        me?.blockedInstances.removeAll { $0.id == instance.id }
    }

    private func setBlock(_ instance: BlockedInstance, _ block: Bool) async throws {
        guard let client else { throw LemmyError.notLoggedIn }
        do {
            try await client.block(instanceID: instance.id, block)
        } catch {
            // It can take two requests, so half of it may have worked: read what is blocked now.
            await refreshSession()
            throw error
        }
    }

    // MARK: Inbox

    /// What the Inbox tab badge shows.
    private(set) var unread: UnreadCounts = .zero

    func refreshUnread() async {
        guard let client, client.isAuthenticated else {
            unread = .zero
            return
        }
        // A failed check keeps the last count rather than hiding the badge.
        if let counts = try? await client.unreadCounts() { unread = counts }
    }

    /// Reports and join requests waiting in the communities you moderate.
    private(set) var moderationCounts = ModerationCounts()
    var reportCount: Int { moderationCounts.reports }

    /// Whether you can remove, lock and ban here: as one of its moderators, or as an admin.
    func canModerate(_ community: Community) -> Bool {
        me?.canModerate(communityID: community.id) ?? false
    }

    var isModerator: Bool { me.map { $0.isAdmin || !$0.moderates.isEmpty } ?? false }
    var isAdmin: Bool { me?.isAdmin ?? false }

    func refreshReportCount() async {
        guard let client, isModerator else {
            moderationCounts = ModerationCounts()
            return
        }
        let session = sessionID
        // A failed check keeps the last count.
        if let counts = try? await client.moderationCounts(asAdmin: isAdmin), sessionID == session { moderationCounts = counts }
    }

    /// Lowers the badge at once when items are read here; the next refresh corrects it.
    func noteRead(_ count: Int) {
        unread.total = max(0, unread.total - count)
    }

    func noteAllRead() {
        unread = .zero
    }

    // MARK: Content preferences

    /// The app's own NSFW choices, per account on this device.
    private var nsfwPrefsByAccount: [String: NSFWPrefs]

    var nsfwPrefs: NSFWPrefs {
        guard let id = activeAccount?.id else { return NSFWPrefs() }
        return nsfwPrefsByAccount[id] ?? NSFWPrefs()
    }

    func setNSFWPrefs(_ prefs: NSFWPrefs) {
        guard let id = activeAccount?.id else { return }
        nsfwPrefsByAccount[id] = prefs
        NSFWPrefs.save(nsfwPrefsByAccount, to: defaults)
    }

    /// What feeds leave out and what starts blurred: the account's switches on the
    /// instance plus the app's finer choices.
    var nsfw: NSFWPolicy {
        guard let account = activeAccount, !account.isGuest else { return .signedOut }
        let prefs = nsfwPrefs
        guard let me else {
            // Until the account has loaded its follows are unknown, so leave out what
            // might not belong rather than show it for a moment, and blur everything.
            return NSFWPolicy(
                accountShowsNSFW: true,
                showOnFrontPage: prefs.showOnFrontPage && prefs.frontPageScope == .all
            )
        }
        let blur: NSFWBlurScope = !me.blurNSFW ? .nowhere : prefs.blurOnlyInLists ? .lists : .everywhere
        return NSFWPolicy(
            accountShowsNSFW: me.showNSFW, showOnFrontPage: prefs.showOnFrontPage,
            frontPageScope: prefs.frontPageScope, blurScope: blur,
            joinedCommunityIDs: Set(me.follows.map(\.id)), ownPersonID: me.person.id
        )
    }

    /// Goes up when a setting changes what the instance sends, so feeds load again.
    private(set) var feedSettingsVersion = 0

    /// Changes when feeds have to load again to follow the settings: the account loaded,
    /// or an NSFW or account setting changed. Joining a community does not count.
    var feedFilterKey: String {
        let policy = nsfw
        return "\(me != nil)|\(policy.accountShowsNSFW)|\(policy.showOnFrontPage)|\(policy.frontPageScope)|\(feedSettingsVersion)"
    }

    /// How the account wants things to look; Lemmy's defaults for guests.
    var display: DisplayPreferences { me?.display ?? DisplayPreferences() }
    var showsScores: Bool { display.showScores ?? true }

    /// Takes in settings saved on the instance, so the app follows them at once.
    func accountSettingsSaved(_ settings: AccountSettings, reloadFeeds: Bool) {
        me?.showNSFW = settings.showNSFW
        me?.blurNSFW = settings.blurNSFW
        me?.display = settings.display
        if reloadFeeds { feedSettingsVersion += 1 }
    }

    // MARK: Settings backup

    struct HeldBackup {
        let backup: SettingsBackup
        let date: Date
    }

    /// The last backup made of each account since the app opened. Instances often allow only
    /// one a day, so it is not thrown away when the save sheet is closed.
    private var heldBackups: [String: HeldBackup] = [:]
    var heldBackup: HeldBackup? { activeAccount.flatMap { heldBackups[$0.id] } }

    func holdBackup(_ backup: SettingsBackup, for account: Account) {
        heldBackups[account.id] = HeldBackup(backup: backup, date: .now)
    }

    /// Picks up what a restore changed at once. The lists follow later, on the next refresh.
    func settingsRestored() async {
        await refreshSession()
        feedSettingsVersion += 1
    }

    // MARK: Custom emojis

    /// The instance's own emojis, fetched once per account when a composer first asks.
    private(set) var customEmojis: [CustomEmoji] = []
    private var emojisLoadedFor: String?

    func loadCustomEmojis() async {
        let session = sessionID
        guard emojisLoadedFor != session, let client else { return }
        emojisLoadedFor = session
        let emojis = (try? await client.customEmojis()) ?? []
        // The account may have changed while this was loading.
        if sessionID == session { customEmojis = emojis }
    }
}
