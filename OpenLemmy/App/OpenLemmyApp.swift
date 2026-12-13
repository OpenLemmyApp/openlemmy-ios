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

    var body: some View {
        @Bindable var app = app
        TabView {
            Tab("Home", systemImage: "house") {
                FeedView()
            }
            Tab("Inbox", systemImage: "tray") {
                ComingSoonView(title: "Inbox", systemImage: "tray")
            }
            Tab("Account", systemImage: "person.crop.circle") {
                AccountView()
            }
            Tab("Search", systemImage: "magnifyingglass", role: .search) {
                ComingSoonView(title: "Search", systemImage: "magnifyingglass")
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
