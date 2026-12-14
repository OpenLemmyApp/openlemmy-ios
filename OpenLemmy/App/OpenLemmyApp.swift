import SwiftUI
import OpenLemmyKit

@main
struct OpenLemmyApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .task { await model.start() }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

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
        // Content links come from strangers: only the web and email open. See SafeLinks.
        .environment(\.openURL, OpenURLAction { [host = model.activeAccount?.host] url in
            guard let safe = SafeLinks.resolve(url, relativeTo: host) else { return .discarded }
            return .systemAction(safe)
        })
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
            .minimizesTabBarOnScroll()

            if home.isMenuOpen {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .onTapGesture { home.isMenuOpen = false }
                    .transition(.opacity)
                    .accessibilityLabel("Close menu")
                    .accessibilityAddTraits(.isButton)

                SideMenu()
                    .frame(width: menuWidth)
                    .frame(maxHeight: .infinity)
                    .background(Color(.systemBackground).ignoresSafeArea())
                    .offset(x: min(menuDrag, 0))
                    .gesture(
                        DragGesture()
                            .onChanged { menuDrag = $0.translation.width }
                            .onEnded { value in
                                if value.translation.width < -menuWidth / 3 { home.isMenuOpen = false }
                                menuDrag = 0
                            }
                    )
                    .transition(.move(edge: .leading))
            }
        }
        .animation(.snappy(duration: 0.28), value: home.isMenuOpen)
        .environment(home)
        .task(id: "\(app.sessionID)-\(app.client?.isAuthenticated == true)-\(scenePhase == .active)") {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await app.refreshUnread()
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
    func minimizesTabBarOnScroll() -> some View {
        if #available(iOS 26.0, *) {
            tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }
}
