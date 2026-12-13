import SwiftUI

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
        switch model.phase {
        case .launching:
            ProgressView()
        case .onboarding:
            OnboardingFlow()
        case .ready:
            MainTabView()
        }
    }
}

struct MainTabView: View {
    var body: some View {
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
