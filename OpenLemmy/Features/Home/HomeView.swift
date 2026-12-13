import SwiftUI
import OpenLemmyKit

/// The Home tab: menu, search bar and "+" on top, then the feed.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home

    var body: some View {
        @Bindable var home = home
        NavigationStack(path: $home.path) {
            PostListView(feed: home.feed) {
                FeedControls(feed: home.feed, listings: availableListings)
            }
            .toolbar(.hidden, for: .navigationBar)
            .topBar { header }
            .overlay(alignment: .leading) { edgeSwipeArea }
            .homeRouteDestinations()
        }
        .routes(into: $home.path)
        .sheet(isPresented: $home.isComposing) {
            PostComposer { post in home.path.append(.post(post)) }
        }
        #if DEBUG
        // Lets the composer be checked in the simulator without an account. Never in release builds.
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("-OpenLemmyDebugComposer") { home.isComposing = true }
        }
        .task {
            // -OpenLemmyDebugProfile <person id> opens that profile once the feed has settled.
            let id = UserDefaults.standard.integer(forKey: "OpenLemmyDebugProfile")
            guard id > 0 else { return }
            try? await Task.sleep(for: .seconds(2))
            home.path.append(.person(Person(id: id, name: "")))
        }
        #endif
        .task(id: app.sessionID) {
            home.path = []
            if app.activeAccount?.isGuest == false {
                home.feed.listing = .subscribed
            } else if home.feed.listing == .subscribed {
                home.feed.listing = .all
            }
            await home.feed.reload(using: app.client)
        }
    }

    private var availableListings: [ListingType] {
        app.activeAccount?.isGuest == false ? ListingType.allCases : [.local, .all]
    }

    private var header: some View {
        HStack(spacing: 10) {
            GlassIconButton("Menu", systemImage: "line.3.horizontal") {
                home.isMenuOpen = true
            }

            Button {
                home.path.append(.search)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                    Text("Search Lemmy")
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .frame(height: 44)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .glassBackground(in: Capsule())

            GlassIconButton("New post", systemImage: "plus") {
                if app.requireSignIn() { home.isComposing = true }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    /// Swiping right from the left edge opens the side menu, as in other apps.
    private var edgeSwipeArea: some View {
        Color.clear
            .frame(width: 16)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 12).onEnded { value in
                    if value.translation.width > 50 { home.isMenuOpen = true }
                }
            )
    }
}
