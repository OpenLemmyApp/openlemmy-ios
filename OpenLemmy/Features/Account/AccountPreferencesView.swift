import SwiftUI
import Observation
import OpenLemmyKit

/// Loads and saves the account's settings on the instance, one change at a time.
@MainActor
@Observable
final class AccountPreferencesModel {
    private(set) var settings: AccountSettings?
    private(set) var languages: [Language] = []
    private(set) var loadError: String?
    var saveError: String?
    private(set) var savingCount = 0

    func load(using client: (any LemmyClient)?) async {
        guard let client else { return }
        loadError = nil
        do {
            let info = try await client.accountSettings()
            settings = info.settings
            languages = info.languages
        } catch {
            loadError = error.shownMessage
        }
    }

    /// Shows the change at once and sends only that change. If the instance refuses it,
    /// reads everything again, so the screen shows what is really saved.
    func change(
        using app: AppModel, reloadFeeds: Bool = false, _ edit: (inout AccountSettings) -> Void
    ) async {
        guard let client = app.client, let old = settings else { return }
        var new = old
        edit(&new)
        guard new != old else { return }
        settings = new
        saveError = nil
        savingCount += 1
        defer { savingCount -= 1 }
        do {
            try await client.saveAccountSettings(new, from: old)
            app.accountSettingsSaved(settings ?? new, reloadFeeds: reloadFeeds)
        } catch {
            saveError = error.shownMessage
            await load(using: client)
        }
    }
}

/// The pages of Settings. Each mixes what is saved on the instance (it applies on the web
/// too) with the app's own choices kept on this device.
enum SettingsPage {
    case content, account, notifications, privacy

    var title: LocalizedStringKey {
        switch self {
        case .content: "Content"
        case .account: "Account"
        case .notifications: "Notifications"
        case .privacy: "Privacy"
        }
    }
}

struct AccountPreferencesView: View {
    let page: SettingsPage

    @Environment(AppModel.self) private var app
    @State private var model = AccountPreferencesModel()
    @State private var email = ""
    @AppStorage(VideoHostPrefs.redGifsKey) private var redGifs = false
    // Content, on this device.
    @AppStorage(AppPrefs.startFeedKey) private var startFeed = ListingType.all
    @AppStorage(AppPrefs.commentSortKey) private var commentSort = CommentSort.hot
    @AppStorage(FeedModel.hideReadKey) private var hideRead = false
    @State private var postSort = AppPrefs.postSort
    // Account.
    @State private var confirmingSignOut = false
    @State private var deletingAccount = false
    @State private var changingPassword = false
    @State private var hidingNSFW = false
    @Environment(\.scenePhase) private var scenePhase
    // Privacy, on this device.
    @AppStorage(DeleteChoices.alwaysEraseKey) private var alwaysErase = false
    @AppStorage(PrivacyPrefs.appLockKey) private var appLock = false
    @AppStorage(PrivacyPrefs.coverKey) private var hideInSwitcher = false
    @AppStorage(PrivacyPrefs.cleanLinksKey) private var cleanLinks = true
    @AppStorage(PrivacyPrefs.externalImagesKey) private var externalImages = true
    @State private var lockError: String?
    @State private var cacheSize: Int64?

    private var isV4: Bool { app.client?.apiVersion == .v4 }
    private var isSignedIn: Bool { app.activeAccount?.isGuest == false }

    var body: some View {
        Form {
            if let message = model.saveError {
                Section { Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            }
            switch page {
            case .content: contentPage
            case .account: accountPage
            case .notifications: notificationsPage
            case .privacy: privacyPage
            }
        }
        .navigationTitle(page.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.savingCount > 0 {
                ToolbarItem(placement: .topBarTrailing) { ProgressView() }
            }
        }
        .task {
            guard isSignedIn else { return }
            await model.load(using: app.client)
            email = model.settings?.email ?? ""
        }
        // Back from the instance's website, where NSFW may have been turned on.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, page == .content, isSignedIn, model.savingCount == 0 else { return }
            Task {
                await model.load(using: app.client)
                if let settings = model.settings, settings.showNSFW != app.me?.showNSFW {
                    app.accountSettingsSaved(settings, reloadFeeds: true)
                }
            }
        }
        .onChange(of: postSort) { AppPrefs.postSort = postSort }
        .sheet(isPresented: $deletingAccount) { DeleteAccountView() }
        .sheet(isPresented: $changingPassword) { ChangePasswordView() }
    }

    /// Sections that need the account's settings from the instance: shown once they load.
    @ViewBuilder
    private func fromInstance(@ViewBuilder _ content: (AccountSettings) -> some View) -> some View {
        if isSignedIn {
            if let settings = model.settings {
                content(settings)
            } else if let error = model.loadError {
                Section {
                    Label("Couldn't load your settings", systemImage: "exclamationmark.triangle")
                    Text(error).font(.footnote).foregroundStyle(.secondary)
                    Button("Try again") { Task { await model.load(using: app.client) } }
                }
            } else {
                Section { HStack { Spacer(); ProgressView(); Spacer() } }
            }
        }
    }

    // MARK: Pages

    @ViewBuilder
    private var contentPage: some View {
        Section {
            Picker("Open on", selection: $startFeed) {
                ForEach(ListingType.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Sort posts by", selection: $postSort) {
                ForEach(AppPrefs.offeredPostSorts, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Sort comments by", selection: $commentSort) {
                ForEach(CommentSort.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            if isSignedIn {
                Toggle("Hide read posts", isOn: $hideRead)
            }
        } header: {
            Text("Feeds")
        } footer: {
            if isSignedIn {
                if app.client?.hasReadAndHiddenHistory == true {
                    Text("Where Home starts and how things are first sorted; you can still change them on each page. Read posts are left out the next time a feed loads; hidden posts never show and can be found under History. Kept on this device.")
                } else {
                    Text("Where Home starts and how things are first sorted; you can still change them on each page. Read posts are left out the next time a feed loads; hidden posts never show, and this instance's Lemmy version can't list them. Kept on this device.")
                }
            } else {
                Text("Where Home starts and how things are first sorted; you can still change them on each page. Kept on this device.")
            }
        }
        fromInstance { settings in
            nsfwSection(settings)
            feedsSection(settings)
            displaySection(settings)
            blockingSection(settings)
        }
    }

    @ViewBuilder
    private var accountPage: some View {
        if let account = app.activeAccount {
            Section(account.isGuest ? "Incognito" : "Signed in") {
                if !account.isGuest {
                    LabeledContent("Account", value: account.title)
                }
                if let instance = app.instance {
                    LabeledContent(account.isGuest ? "Posts come from" : "Instance", value: instance.host)
                    LabeledContent("Lemmy version", value: "\(instance.version) (API \(instance.apiVersion.rawValue))")
                }
            }
            fromInstance { settings in
                emailSection(settings)
            }
            if !account.isGuest {
                Section {
                    Button {
                        changingPassword = true
                    } label: {
                        Label("Change password", systemImage: "key")
                    }
                    .tint(.primary)
                    NavigationLink {
                        TwoFactorView()
                    } label: {
                        Label("Two-factor sign-in", systemImage: "lock.shield")
                    }
                    NavigationLink {
                        SignedInDevicesView()
                    } label: {
                        Label("Signed-in devices", systemImage: "laptopcomputer.and.iphone")
                    }
                    if app.client?.hasInvites == true {
                        NavigationLink {
                            InvitesView()
                        } label: {
                            Label("Invites", systemImage: "person.badge.plus")
                        }
                    }
                    NavigationLink {
                        SettingsBackupView()
                    } label: {
                        Label("Back up and restore", systemImage: "externaldrive")
                    }
                } header: {
                    Text("Security")
                }
            }
            fromInstance { settings in
                accountSection()
                webDefaultsSection(settings)
            }
            Section {
                Button(account.isGuest ? "Stop browsing incognito" : "Sign out", role: .destructive) {
                    confirmingSignOut = true
                }
                if !account.isGuest {
                    Button("Delete account…", role: .destructive) {
                        deletingAccount = true
                    }
                }
            } footer: {
                if !account.isGuest {
                    Text("Deleting removes your account from \(account.host) permanently. Signing out only removes it from this device.")
                }
            }
            .confirmationDialog(
                account.isGuest ? String(localized: "Stop browsing incognito?") : String(localized: "Remove \(account.title) from this device?"),
                isPresented: $confirmingSignOut,
                titleVisibility: .visible
            ) {
                Button(account.isGuest ? "Stop" : "Sign out", role: .destructive) {
                    Task { await app.signOut(account) }
                }
            }
        }
    }

    @ViewBuilder
    private var privacyPage: some View {
        if isSignedIn {
            Section {
                Toggle("Always erase when deleting", isOn: $alwaysErase)
            } footer: {
                Text("Lemmy keeps what you delete so it can be restored. With this on, Delete first replaces the text with “\(Erased.placeholder)”, so nothing readable is kept. The erased text can't be brought back.")
            }
            fromInstance { settings in
                messagesSection(settings)
            }
        }

        Section {
            if let method = PrivacyShield.method {
                Toggle("Lock with \(method)", isOn: Binding(
                    get: { appLock },
                    set: { on in
                        guard on else { appLock = false; return }
                        // Only someone who can unlock the phone turns the lock on.
                        Task {
                            do {
                                try await PrivacyShield.authenticate(String(localized: "Turn on the app lock"))
                                appLock = true
                                lockError = nil
                            } catch {
                                lockError = PrivacyShield.isCancel(error) ? nil : error.localizedDescription
                            }
                        }
                    }
                ))
            } else {
                Label("Set a passcode on the phone to use the app lock.", systemImage: "lock.slash")
                    .foregroundStyle(.secondary)
            }
            Toggle("Hide in the app switcher", isOn: $hideInSwitcher)
            if let lockError {
                Text(lockError).font(.footnote).foregroundStyle(.red)
            }
        } header: {
            Text("This device")
        } footer: {
            Text("The lock asks when the app opens and when it comes back from the background. Hiding covers the app while you switch apps, so its last screen doesn't show there.")
        }

        Section {
            Toggle("Remove tracking from links", isOn: $cleanLinks)
        } footer: {
            Text("Takes utm_, fbclid and similar tags off links you open or post. They tell a site where the click came from; the page is the same without them.")
        }

        Section {
            Toggle("Load pictures from other sites", isOn: $externalImages)
        } footer: {
            Text("Each site a picture comes from sees your IP address. Off: only pictures stored on your instance load by themselves. Others wait for a tap, and small ones such as profile pictures from other instances stay blank.")
        }

        Section {
            Button("Clear pictures and videos kept on this device", role: .destructive) {
                DeviceCaches.removeAll()
                Task {
                    // The caches let go of their files a moment later.
                    try? await Task.sleep(for: .seconds(1))
                    cacheSize = await Task.detached { DeviceCaches.size() }.value
                }
            }
            .disabled(cacheSize == 0)
        } footer: {
            if let cacheSize {
                Text("Kept so they don't download again: \(cacheSize.formatted(.byteCount(style: .file))).")
            }
        }
        .task { cacheSize = await Task.detached { DeviceCaches.size() }.value }

        Section {
            Label("Photos you upload lose their location and camera details: they are saved again before they are sent.", systemImage: "location.slash")
            Label("While you are signed in, your instance records which posts you open, to mark them read.", systemImage: "eye")
            Label("Who voted is visible to the community's moderators and to the admins of the instances your votes reach.", systemImage: "arrow.up.arrow.down")
        } header: {
            Text("Good to know")
        }
        .font(.footnote)
    }

    @ViewBuilder
    private var notificationsPage: some View {
        Section {
            Label("No push notifications", systemImage: "bell.slash")
        } footer: {
            Text("OpenLemmy doesn't send push notifications, so nothing about you goes through Apple's notification servers. While the app is open it checks your inbox every minute.")
        }
        fromInstance { settings in
            Section {
                if let notify = setting(\.sendNotificationsToEmail) {
                    Toggle("Email me replies and messages", isOn: notify)
                        .disabled(settings.email.isEmpty)
                }
            } header: {
                Text("Email")
            } footer: {
                if settings.email.isEmpty {
                    Text("Add an email address under Account first.")
                } else {
                    Text("Your instance sends them to \(settings.email). Your instance's admins see the address, and the mail goes through their mail provider.")
                }
            }
        }
    }

    /// A binding that saves on the instance when it changes.
    private func setting<Value: Equatable>(
        _ path: WritableKeyPath<AccountSettings, Value>, reloadFeeds: Bool = false
    ) -> Binding<Value>? {
        guard let settings = model.settings else { return nil }
        return Binding(
            get: { model.settings?[keyPath: path] ?? settings[keyPath: path] },
            set: { value in
                Task { await model.change(using: app, reloadFeeds: reloadFeeds) { $0[keyPath: path] = value } }
            }
        )
    }

    private var prefs: Binding<NSFWPrefs> {
        Binding(get: { app.nsfwPrefs }, set: { app.setNSFWPrefs($0) })
    }

    // MARK: Sections

    /// Blurring at all is the account's `blur_nsfw` (the web follows it too); only in
    /// lists is the app's own choice on top of it.
    private func blurScope(_ settings: AccountSettings) -> Binding<NSFWBlurScope> {
        Binding(
            get: {
                guard model.settings?.blurNSFW ?? settings.blurNSFW else { return .nowhere }
                return app.nsfwPrefs.blurOnlyInLists ? .lists : .everywhere
            },
            set: { scope in
                var local = app.nsfwPrefs
                local.blurOnlyInLists = scope == .lists
                app.setNSFWPrefs(local)
                let blur = scope != .nowhere
                if blur != (model.settings?.blurNSFW ?? settings.blurNSFW) {
                    Task { await model.change(using: app) { $0.blurNSFW = blur } }
                }
            }
        )
    }

    @ViewBuilder
    private func nsfwSection(_ settings: AccountSettings) -> some View {
        // The app turns this off but never on. App Review Guideline 1.2: NSFW from a web
        // service may only show once the user turned it on at the service's website.
        Section {
            if settings.showNSFW {
                Button("Hide all NSFW content", role: .destructive) { hidingNSFW = true }
                    .confirmationDialog("Hide all NSFW content?", isPresented: $hidingNSFW, titleVisibility: .visible) {
                        Button("Hide", role: .destructive) {
                            Task { await model.change(using: app, reloadFeeds: true) { $0.showNSFW = false } }
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("To show it again, turn it on at your instance's website.")
                    }
            } else {
                LabeledContent("NSFW content", value: String(localized: "Hidden"))
                if app.instance?.allowsNSFW != false { InstanceSettingsButton() }
            }
        } header: {
            Text("NSFW")
        } footer: {
            if settings.showNSFW {
                Text("Communities, posts you open, profiles and search show NSFW posts. Below you choose what the home feed shows and what is blurred.")
            } else if let instance = app.instance, !instance.allowsNSFW {
                Text("\(instance.host) doesn't allow NSFW content.")
            } else {
                Text("No NSFW posts anywhere in the app. To show them, sign in on your instance's website, turn on “Show NSFW content” in its settings and save. Then come back here.")
            }
        }

        if settings.showNSFW {
            Section {
                Toggle("Show in the home feed", isOn: prefs.showOnFrontPage)
                if app.nsfwPrefs.showOnFrontPage {
                    Picker("From", selection: prefs.frontPageScope) {
                        Text("All communities").tag(NSFWFeedScope.all)
                        Text("Communities I joined").tag(NSFWFeedScope.joined)
                    }
                }
            } header: {
                Text("Home feed")
            } footer: {
                if !app.nsfwPrefs.showOnFrontPage {
                    Text("All, Local and Subscribed leave NSFW posts out. You still see them when you open a community. Kept on this device.")
                } else if app.nsfwPrefs.frontPageScope == .joined {
                    Text("All and Local show NSFW posts only from communities you joined. Kept on this device.")
                } else {
                    Text("All, Local and Subscribed show every NSFW post. Kept on this device.")
                }
            }

            Section {
                Picker("Blur NSFW images", selection: blurScope(settings)) {
                    Text("Everywhere").tag(NSFWBlurScope.everywhere)
                    Text("Only in lists").tag(NSFWBlurScope.lists)
                    Text("Nowhere").tag(NSFWBlurScope.nowhere)
                }
            } footer: {
                switch blurScope(settings).wrappedValue {
                case .everywhere:
                    Text("Blurred everywhere until you tap them.")
                case .lists:
                    Text("Blurred in the home feed, profiles, search and saved posts, which can come up in front of others. Not blurred on a community's page or a post you opened.")
                case .nowhere:
                    Text("Nothing is blurred. Blurring on or off is saved on your account, so it applies on the web too.")
                }
            }

            Section {
                Toggle("Play RedGifs videos in the app", isOn: $redGifs)
            } footer: {
                Text("Off: RedGifs posts show as links. On: tapping play asks api.redgifs.com for the video and downloads it from media.redgifs.com, so RedGifs sees your IP address unless Tor is on. No cookies are kept. Kept on this device.")
            }
        }
    }

    @ViewBuilder
    private func feedsSection(_ settings: AccountSettings) -> some View {
        Section {
            if let bots = setting(\.showBotAccounts, reloadFeeds: true) {
                Toggle("Show posts from bots", isOn: bots)
            }
            if isV4, settings.hidePostsWithMedia != nil {
                Toggle("Hide posts with images or video", isOn: Binding(
                    get: { model.settings?.hidePostsWithMedia ?? false },
                    set: { value in
                        Task { await model.change(using: app, reloadFeeds: true) { $0.hidePostsWithMedia = value } }
                    }
                ))
            }
            NavigationLink {
                LanguagesView(model: model)
            } label: {
                LabeledContent("Languages", value: languageSummary(settings))
            }
        } header: {
            Text("Filters")
        } footer: {
            Text("Posts in languages you didn't choose are left out of feeds. Keep “Undetermined” to see posts without a language.")
        }
    }

    @ViewBuilder
    private func blockingSection(_ settings: AccountSettings) -> some View {
        Section {
            NavigationLink {
                BlockedView()
            } label: {
                Label("People, communities and instances", systemImage: "hand.raised")
            }
            if let keywords = settings.blockedKeywords {
                NavigationLink {
                    BlockedKeywordsView(model: model)
                } label: {
                    LabeledContent {
                        Text(keywords.isEmpty ? String(localized: "None") : "\(keywords.count)")
                    } label: {
                        Label("Keywords", systemImage: "text.badge.xmark")
                    }
                }
            }
        } header: {
            Text("Blocked")
        } footer: {
            if settings.blockedKeywords != nil {
                Text("Blocked people, communities and instances don't show in your feeds. Posts with a blocked keyword in the title, body or link are left out.")
            } else {
                Text("Blocked people, communities and instances don't show in your feeds.")
            }
        }
    }

    @ViewBuilder
    private func displaySection(_ settings: AccountSettings) -> some View {
        Section {
            if settings.display.showScores != nil {
                Toggle("Show vote counts", isOn: Binding(
                    get: { model.settings?.display.showScores ?? true },
                    set: { value in Task { await model.change(using: app) { $0.display.showScores = value } } }
                ))
            }
            if let avatars = setting(\.display.showAvatars) {
                Toggle("Show profile pictures", isOn: avatars)
            }
            if let collapse = setting(\.display.collapseBotComments) {
                Toggle("Collapse comments by bots", isOn: collapse)
            }
            if settings.display.animatedImages != nil {
                Toggle("Play GIFs and moving pictures", isOn: Binding(
                    get: { model.settings?.display.animatedImages ?? true },
                    set: { value in Task { await model.change(using: app) { $0.display.animatedImages = value } } }
                ))
            }
        } header: {
            Text("Display")
        } footer: {
            Text("Saved on your account, so these apply on the web too. You can still vote when counts are hidden. Community pictures always show. Tap a collapsed comment to open it. With Reduce Motion on, moving pictures stay still.")
        }
    }

    private func languageSummary(_ settings: AccountSettings) -> String {
        let chosen = Set(settings.discussionLanguages)
        if chosen.isEmpty || chosen.isSuperset(of: model.languages.map(\.id)) {
            return String(localized: "All")
        }
        let names = model.languages.filter { chosen.contains($0.id) && $0.id != Language.undeterminedID }.map(\.displayName)
        if names.count <= 2 { return names.joined(separator: ", ") }
        return String(localized: "\(names.count) languages")
    }

    @ViewBuilder
    private func messagesSection(_ settings: AccountSettings) -> some View {
        if settings.privateMessagesEnabled != nil {
            Section {
                Toggle("Allow private messages", isOn: Binding(
                    get: { model.settings?.privateMessagesEnabled ?? true },
                    set: { value in Task { await model.change(using: app) { $0.privateMessagesEnabled = value } } }
                ))
            } footer: {
                Text("When off, nobody can send you private messages, and you can't send any.")
            }
        }
    }

    @ViewBuilder
    private func emailSection(_ settings: AccountSettings) -> some View {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        Section {
            TextField("Email address", text: $email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if trimmed != settings.email {
                Button("Save email address") {
                    Task {
                        await model.change(using: app) { $0.email = trimmed }
                        // An instance that checks addresses keeps the old one until the
                        // link is opened, so show what it really has now.
                        await model.load(using: app.client)
                        email = model.settings?.email ?? email
                    }
                }
                .disabled(!trimmed.isEmpty && !trimmed.contains("@"))
            } else if !settings.email.isEmpty {
                LabeledContent("Verified", value: settings.emailVerified ? String(localized: "Yes") : String(localized: "No"))
            }
        } header: {
            Text("Email")
        } footer: {
            Text("Your email address is only seen by your instance's admins. If the instance checks addresses, it sends a link to the new one and the change applies once you open it.")
        }
    }

    @ViewBuilder
    private func accountSection() -> some View {
        Section {
            if let bot = setting(\.isBotAccount) {
                Toggle("This is a bot account", isOn: bot)
            }
        } footer: {
            Text("Bot accounts are marked as bots, and people who hide bots don't see them.")
        }
    }

    @ViewBuilder
    private func webDefaultsSection(_ settings: AccountSettings) -> some View {
        Section {
            Picker("Feed", selection: Binding(
                get: { model.settings?.defaultListing },
                set: { value in Task { await model.change(using: app) { $0.defaultListing = value } } }
            )) {
                if settings.defaultListing == nil { Text("Other").tag(ListingType?.none) }
                ForEach(ListingType.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
            }
            Picker("Sort posts by", selection: Binding(
                get: { model.settings?.defaultSort },
                set: { value in Task { await model.change(using: app) { $0.defaultSort = value } } }
            )) {
                if settings.defaultSort == nil { Text("Other").tag(PostSort?.none) }
                ForEach(PostSort.simpleCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                ForEach(TopWindow.allCases, id: \.self) { Text($0.title).tag(Optional(PostSort.top($0))) }
            }
            if isV4 {
                Picker("Sort comments by", selection: Binding(
                    get: { model.settings?.defaultCommentSort },
                    set: { value in Task { await model.change(using: app) { $0.defaultCommentSort = value } } }
                )) {
                    if settings.defaultCommentSort == nil { Text("Other").tag(CommentSort?.none) }
                    ForEach(CommentSort.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                }
            }
        } header: {
            Text("On the web")
        } footer: {
            Text("What Lemmy's website, and apps that follow it, open with. OpenLemmy opens on All and keeps the sort you pick in the feed.")
        }
    }
}

/// Words that keep a post out of your feeds. Lemmy 1.0 and later.
struct BlockedKeywordsView: View {
    let model: AccountPreferencesModel

    @Environment(AppModel.self) private var app
    @State private var text = ""

    private var keywords: [String] { model.settings?.blockedKeywords ?? [] }
    private var cleaned: String? { BlockedKeyword.cleaned(text, existing: keywords) }

    var body: some View {
        List {
            if let message = model.saveError {
                Section { Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            }
            Section {
                HStack {
                    TextField("Add a keyword", text: $text)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit(add)
                    Button("Add", action: add).disabled(cleaned == nil)
                }
            } footer: {
                Text("Posts with a keyword in their title, link or text are left out of feeds. 3 to 50 characters each.")
            }
            Section {
                ForEach(keywords.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }, id: \.self) { keyword in
                    HStack {
                        // Verbatim: it is the user's own text.
                        Text(verbatim: keyword)
                        Spacer()
                        Button { save(keywords.filter { $0 != keyword }) } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove \(keyword)")
                    }
                }
            }
        }
        // Each save sends the whole list, so they go one after another.
        .disabled(model.savingCount > 0)
        .navigationTitle("Blocked keywords")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func add() {
        guard let cleaned else { return }
        text = ""
        save(keywords + [cleaned])
    }

    private func save(_ list: [String]) {
        Task { await model.change(using: app, reloadFeeds: true) { $0.blockedKeywords = list } }
    }
}

/// Choose which languages you want to read.
struct LanguagesView: View {
    let model: AccountPreferencesModel

    @Environment(AppModel.self) private var app
    @State private var chosen: Set<Int> = []
    @State private var original: Set<Int> = []
    @State private var query = ""
    @State private var loaded = false

    /// Undetermined first, then by name in the reader's language.
    private var sorted: [Language] {
        model.languages.sorted { a, b in
            if a.id == Language.undeterminedID { return b.id != Language.undeterminedID }
            if b.id == Language.undeterminedID { return false }
            return a.displayName.localizedCaseInsensitiveCompare(b.displayName) == .orderedAscending
        }
    }

    private var shown: [Language] {
        let all = sorted
        let term = query.trimmingCharacters(in: .whitespaces)
        guard !term.isEmpty else { return all }
        return all.filter {
            $0.displayName.localizedCaseInsensitiveContains(term)
                || $0.name.localizedCaseInsensitiveContains(term)
                || $0.code.localizedCaseInsensitiveCompare(term) == .orderedSame
        }
    }

    var body: some View {
        List {
            if query.isEmpty {
                Section {
                    Button("Choose all") { chosen = Set(model.languages.map(\.id)) }
                    Button("Clear") { chosen = [Language.undeterminedID] }
                } footer: {
                    Text("Changes are saved when you go back.")
                }
            }
            Section {
                ForEach(shown) { language in
                    Button {
                        if chosen.contains(language.id) { chosen.remove(language.id) } else { chosen.insert(language.id) }
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(language.displayName).foregroundStyle(Color.primary)
                                if language.name != language.displayName {
                                    Text(language.name).font(.caption).foregroundStyle(Color.secondary)
                                }
                            }
                            Spacer()
                            if chosen.contains(language.id) {
                                Image(systemName: "checkmark").foregroundStyle(.tint)
                            }
                        }
                    }
                }
            }
        }
        .searchable(text: $query, prompt: "Search languages")
        .navigationTitle("Languages")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            let saved = Set(model.settings?.discussionLanguages ?? [])
            // An empty list on the account means every language.
            chosen = saved.isEmpty ? Set(model.languages.map(\.id)) : saved
            original = chosen
        }
        .onDisappear {
            guard chosen != original, !chosen.isEmpty else { return }
            let languages = Array(chosen)
            Task { await model.change(using: app, reloadFeeds: true) { $0.discussionLanguages = languages } }
        }
    }
}

extension Language {
    /// The language's name in the reader's own language, falling back to its own name.
    var displayName: String {
        if id == Language.undeterminedID { return String(localized: "Undetermined") }
        return Locale.current.localizedString(forLanguageCode: code) ?? name
    }
}
