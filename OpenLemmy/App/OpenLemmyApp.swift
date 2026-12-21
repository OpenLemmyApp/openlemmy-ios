import SwiftUI
import OpenLemmyKit

@main
struct OpenLemmyApp: App {
    @State private var model = AppModel()
    @State private var shield = PrivacyShield()
    @AppStorage(AppPrefs.themeKey) private var theme = AppPrefs.Theme.system
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .accessibilityHidden(shield.isLocked)
                .environment(model)
                .preferredColorScheme(theme.colorScheme)
                .task { await model.start() }
                // Until the first unlock nothing of the app shows; later the shield's own
                // window covers it, sheets included.
                // The window's copy is the one VoiceOver reads.
                .overlay { if shield.isLocked { ShieldView(shield: shield).accessibilityHidden(true) } }
                .onChange(of: scenePhase, initial: true) { _, phase in shield.phaseChanged(phase) }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var externalLink: URL?

    var body: some View {
        Group {
            switch model.phase {
            case .launching:
                ProgressView()
            case .onboarding:
                OnboardingFlow().appAccent()
            case .ready:
                MainTabView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // A safety net for sheets opened from above the tabs: switches keep a visible colour.
        .appAccent()
        // Content links come from strangers: only the web and email open. See SafeLinks.
        .environment(\.openURL, OpenURLAction { [host = model.activeAccount?.host] url in
            guard let safe = SafeLinks.resolve(url, relativeTo: host) else { return .discarded }
            externalLink = safe
            return .handled
        })
        .externalLinks($externalLink)
        .overlay {
            // With Tor on, the app waits here until Tor is connected.
            if model.tor.isEnabled, !model.tor.isReady {
                TorConnectingView()
                    .transition(.opacity)
            }
        }
        .animation(.default, value: model.tor.isReady)
    }
}

struct MainTabView: View {
    @Environment(AppModel.self) private var app
    @State private var home = HomeModel()
    @State private var chats = ChatsModel()
    @State private var menuDrag: CGFloat = 0
    @State private var switcher = AccountSwitcher()
    @State private var isAddingAccount = false
    /// The tab shown when the hold on You began.
    @State private var tabBeforeHold: HomeModel.AppTab?
    /// The signed-in person's picture for the You tab: plain, and ringed when selected.
    @State private var tabAvatar: (plain: UIImage, selected: UIImage)?
    @Environment(\.scenePhase) private var scenePhase

    private let menuWidth: CGFloat = 300

    /// How often the inbox badge is checked while the app is open. There are no push
    /// notifications yet, so this is how new replies and messages show up.
    private static let unreadInterval: Duration = .seconds(60)

    var body: some View {
        @Bindable var app = app
        ZStack(alignment: .leading) {
            TabView(selection: Binding(
                get: { home.selectedTab },
                set: { tab in
                    // The bar sets the tab again when the open one is tapped.
                    if tab == .home, home.selectedTab == .home { home.homeTappedAgain() }
                    home.selectedTab = tab
                }
            )) {
                Tab("Home", systemImage: "house", value: HomeModel.AppTab.home) {
                    HomeView().appAccent()
                }
                Tab("Messages", systemImage: "paperplane", value: HomeModel.AppTab.messages) {
                    MessagesView().appAccent()
                }
                .badge(chats.unreadCount(me: app.me?.person.id ?? -1))
                Tab("Notifications", systemImage: "bell", value: HomeModel.AppTab.inbox) {
                    InboxView().appAccent()
                }
                .badge(app.unread.notifications)
                Tab(value: HomeModel.AppTab.you) {
                    YouView().appAccent()
                } label: {
                    Label {
                        Text("You")
                    } icon: {
                        if let tabAvatar {
                            Image(uiImage: home.selectedTab == .you ? tabAvatar.selected : tabAvatar.plain)
                        } else {
                            Image(systemName: "person.crop.circle")
                        }
                    }
                }
            }
            // The bar marks the chosen tab in white, not the accent colour; the screens
            // inside keep the accent colour.
            .tint(.primary)
            .minimizesTabBarOnScroll(!home.holdsTabBarOpen)
            .imageViewer()
            .commentsSheet()
            .background {
                TabBarLongPress(
                    itemTitle: String(localized: "You"),
                    onBegin: {
                        tabBeforeHold = home.selectedTab
                        switcher.open(barGap: $0)
                    },
                    onMove: { switcher.track($0) },
                    onEnd: { point in
                        switcher.track(point)
                        // The bar picks whichever tab the finger slid over when it lifts;
                        // the hold was about accounts, so go back to where it started.
                        if let tab = tabBeforeHold {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { home.selectedTab = tab }
                        }
                        // Let go on a row: that one. Let go elsewhere: the list stays for a tap.
                        if let row = switcher.highlighted { pick(row) }
                    }
                )
                .frame(width: 0, height: 0)
            }
            .overlay {
                if switcher.isShown {
                    ZStack(alignment: .bottomTrailing) {
                        Color.black.opacity(0.001)
                            .onTapGesture { switcher.close() }
                            .accessibilityLabel("Close accounts")
                            .accessibilityAddTraits(.isButton)
                        AccountSwitcherMenu(switcher: switcher, onPick: pick)
                            .padding(.trailing, 16)
                            .padding(.bottom, switcher.barGap + 10)
                            .transition(.scale(scale: 0.4, anchor: .bottomTrailing).combined(with: .opacity))
                    }
                    .ignoresSafeArea()
                }
            }
            .animation(.snappy(duration: 0.25), value: switcher.isShown)
            .overlay(alignment: .top) {
                if let notice = home.notice {
                    NoticeCapsule(text: notice)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .task(id: notice) {
                            try? await Task.sleep(for: .seconds(2.2))
                            home.notice = nil
                        }
                }
            }
            .animation(.snappy(duration: 0.25), value: home.notice)
            .task(id: "\(app.sessionID)|\(app.activeAccount?.avatarURL?.absoluteString ?? "")") { await loadTabAvatar() }
            // A guest has no profile for the You tab to show: start them on the feed.
            .onChange(of: app.sessionID) {
                if app.activeAccount?.isGuest == true { home.selectedTab = .home }
            }
            .sheet(isPresented: $isAddingAccount) {
                OnboardingFlow(onFinish: { isAddingAccount = false }).appAccent()
            }

            if home.isMenuOpen {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .onTapGesture { home.isMenuOpen = false }
                    // Swiping left anywhere closes the menu, not only on the menu itself.
                    .gesture(closeMenuDrag)
                    .transition(.opacity)
                    .accessibilityLabel("Close menu")
                    .accessibilityAddTraits(.isButton)

                SideMenu()
                    .frame(width: menuWidth)
                    .frame(maxHeight: .infinity)
                    .background(Color(.systemBackground).ignoresSafeArea())
                    .offset(x: min(menuDrag, 0))
                    // Alongside the menu's own scrolling and buttons, so a sideways swipe
                    // over a row still closes it.
                    .simultaneousGesture(closeMenuDrag)
                    .transition(.move(edge: .leading))
            }
        }
        .animation(.snappy(duration: 0.28), value: home.isMenuOpen)
        .environment(home)
        .environment(chats)
        // Each account's chats are kept apart; guests have none.
        .onChange(of: "\(app.activeAccount?.id ?? "")|\(app.client?.isAuthenticated == true)", initial: true) {
            chats.activate(accountID: app.client?.isAuthenticated == true ? app.activeAccount?.id : nil)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { chats.appLeft() }
        }
        .task(id: "\(app.sessionID)-\(app.client?.isAuthenticated == true)-\(scenePhase == .active)") {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await app.refreshUnread()
                await app.refreshReportCount()
                // New messages for the Messages badge: only when the server says there are some.
                if (app.unread.messages ?? 1) > 0 || !chats.hasSynced {
                    await chats.refresh(using: app.client, everything: false)
                }
                try? await Task.sleep(for: Self.unreadInterval)
            }
        }
        .alert("Sign in to join in", isPresented: $app.isSignInPromptShown) {
            Button("Sign in") { app.isSignInSheetShown = true }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Voting, posting and commenting need an account. Sign in with one from any instance.")
        }
        .sheet(isPresented: $app.isSignInSheetShown) {
            NavigationStack {
                // Only incognito browsing asks to sign in, and that can be to any instance.
                LoginView(presetHost: nil, onFinish: { app.isSignInSheetShown = false })
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { app.isSignInSheetShown = false }
                        }
                    }
            }
        }
    }
}

extension MainTabView {
    /// A row of the account list was chosen.
    fileprivate func pick(_ row: String) {
        switcher.close()
        if row == AccountSwitcher.addRowID {
            isAddingAccount = true
        } else if row != app.activeAccount?.id, let account = app.accounts.accounts.first(where: { $0.id == row }) {
            Task { await app.activate(account) }
        }
    }

    fileprivate func loadTabAvatar() async {
        // Guests keep the plain person symbol.
        guard let account = app.activeAccount, let name = account.username else {
            tabAvatar = nil
            return
        }
        var picture: CGImage?
        if let url = account.avatarURL {
            picture = try? await ImagePipeline.shared.image(url, maxPixelSize: 96).cgImage
        }
        let scale = UITraitCollection.current.displayScale
        guard let plain = TabAvatar.image(picture: picture, name: name, selected: false, scale: scale),
              let selected = TabAvatar.image(picture: picture, name: name, selected: true, scale: scale)
        else { return }
        tabAvatar = (plain, selected)
    }

    /// Follows the finger to the left and closes the menu past a third of its width
    /// or on a quick flick. Vertical drags are left to the menu's list.
    fileprivate var closeMenuDrag: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                menuDrag = value.translation.width
            }
            .onEnded { value in
                let sideways = abs(value.translation.width) > abs(value.translation.height)
                let flicked = value.predictedEndTranslation.width < -menuWidth / 2
                if sideways, value.translation.width < -menuWidth / 3 || flicked {
                    home.isMenuOpen = false
                }
                withAnimation(.snappy(duration: 0.2)) { menuDrag = 0 }
            }
    }
}

struct ComingSoonView: View {
    let title: LocalizedStringKey
    let systemImage: String

    var body: some View {
        NavigationStack {
            ContentUnavailableView(title, systemImage: systemImage, description: Text("Coming soon."))
                .navigationTitle(title)
        }
    }
}

private extension View {
    /// On iOS 26 the tab bar shrinks to a small glass button while reading down, and
    /// comes back when scrolling up, as in other apps. Earlier versions keep it as it is.
    @ViewBuilder
    func minimizesTabBarOnScroll(_ enabled: Bool = true) -> some View {
        if #available(iOS 26.0, *) {
            tabBarMinimizeBehavior(enabled ? .onScrollDown : .never)
        } else {
            self
        }
    }
}
