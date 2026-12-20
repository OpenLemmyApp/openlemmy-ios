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
            loadError = error.localizedDescription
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
            saveError = error.localizedDescription
            await load(using: client)
        }
    }
}

/// Settings kept on the instance (they apply on the web too) and the app's own NSFW choices.
struct AccountPreferencesView: View {
    @Environment(AppModel.self) private var app
    @State private var model = AccountPreferencesModel()
    @State private var email = ""
    @AppStorage(VideoHostPrefs.redGifsKey) private var redGifs = false

    private var isV4: Bool { app.client?.apiVersion == .v4 }

    var body: some View {
        Form {
            if let settings = model.settings {
                if let message = model.saveError {
                    Section { Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                }
                nsfwSection(settings)
                feedsSection(settings)
                displaySection(settings)
                if isV4 { messagesSection(settings) }
                emailSection(settings)
                accountSection()
                webDefaultsSection(settings)
            } else if let error = model.loadError {
                ContentUnavailableView {
                    Label("Couldn't load your settings", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try again") { Task { await model.load(using: app.client) } }
                }
            }
        }
        .overlay { if model.settings == nil && model.loadError == nil { ProgressView() } }
        .navigationTitle("Content and account")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.savingCount > 0 {
                ToolbarItem(placement: .topBarTrailing) { ProgressView() }
            }
        }
        .task {
            await model.load(using: app.client)
            email = model.settings?.email ?? ""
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
        Section {
            if let show = setting(\.showNSFW, reloadFeeds: true) {
                Toggle("Show NSFW content", isOn: show)
            }
        } header: {
            Text("NSFW")
        } footer: {
            if settings.showNSFW {
                Text("Communities, posts you open, profiles and search show NSFW posts. Below you choose what the home feed shows and what is blurred.")
            } else {
                Text("No NSFW posts anywhere: your instance leaves them out of feeds, communities and search. This is saved on your account, so it applies on the web too.")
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
            if let keywords = settings.blockedKeywords {
                NavigationLink {
                    BlockedKeywordsView(model: model)
                } label: {
                    LabeledContent("Blocked keywords", value: keywords.isEmpty ? String(localized: "None") : "\(keywords.count)")
                }
            }
        } header: {
            Text("Feeds")
        } footer: {
            Text("Posts in languages you didn't choose are left out of feeds. Keep “Undetermined” to see posts without a language.")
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
            if let notify = setting(\.sendNotificationsToEmail) {
                Toggle("Email me replies and messages", isOn: notify)
                    .disabled(settings.email.isEmpty)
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
        } header: {
            Text("Account")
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
