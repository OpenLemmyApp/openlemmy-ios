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
                OnboardingFlow()
            case .ready:
                MainTabView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
    @State private var menuDrag: CGFloat = 0
    @Environment(\.scenePhase) private var scenePhase

    private let menuWidth: CGFloat = 300

    /// How often the inbox badge is checked while the app is open. There are no push
    /// notifications yet, so this is how new replies and messages show up.
    private static let unreadInterval: Duration = .seconds(60)

    var body: some View {
        @Bindable var app = app
        ZStack(alignment: .leading) {
            TabView(selection: $home.selectedTab) {
                Tab("Home", systemImage: "house", value: HomeModel.AppTab.home) {
                    HomeView()
                }
                Tab("Inbox", systemImage: "tray", value: HomeModel.AppTab.inbox) {
                    InboxView()
                }
                .badge(app.unread.total)
                Tab("You", systemImage: "person.crop.circle", value: HomeModel.AppTab.you) {
                    YouView()
                }
            }
            .minimizesTabBarOnScroll(!home.holdsTabBarOpen)
            .imageViewer()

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
        .task(id: "\(app.sessionID)-\(app.client?.isAuthenticated == true)-\(scenePhase == .active)") {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await app.refreshUnread()
                await app.refreshReportCount()
                try? await Task.sleep(for: Self.unreadInterval)
            }
        }
        .alert("Sign in to join in", isPresented: $app.isSignInPromptShown) {
            Button("Sign in") { app.isSignInSheetShown = true }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Voting, posting and commenting need an account on \(app.activeAccount?.host ?? "an instance").")
        }
        .sheet(isPresented: $app.isSignInSheetShown) {
            NavigationStack {
                LoginView(presetHost: app.activeAccount?.host, onFinish: { app.isSignInSheetShown = false })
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
