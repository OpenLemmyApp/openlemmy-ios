import SwiftUI
import OpenLemmyKit

/// The Home tab: menu, search bar and "+" on top, then the feed.
/// Like Reddit's, the header slides away while you read down and comes back when you scroll up.
struct HomeView: View {
    static let buttonSize: CGFloat = 40
    static let headerHeight: CGFloat = buttonSize + 12

    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @State private var scroll = HeaderScrollTracker()
    @State private var scrollOffset: CGFloat = 0
    @State private var position = ScrollPosition(edge: .top)

    var body: some View {
        @Bindable var home = home
        NavigationStack(path: $home.path) {
            PostListView(feed: home.feed) {
                FeedControls(feed: home.feed, listings: availableListings)
            }
            .scrollPosition($position)
            .onChange(of: home.scrollToTopRequests) { scrollToTop() }
            .toolbar(.hidden, for: .navigationBar)
            .contentMargins(.top, Self.headerHeight, for: .scrollContent)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                scrollOffset = offset
                let wasHidden = scroll.isHidden
                scroll.update(offset: offset, headerHeight: Self.headerHeight)
                // Scrolling up brings back both the search bar and the tab bar.
                if wasHidden, !scroll.isHidden { home.showTabBar() }
            }
            .overlay(alignment: .top) { slidingHeader }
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
            // All unless App settings say otherwise: Subscribed is empty for a new account,
            // and a guest has nothing to be subscribed to.
            let start = AppPrefs.startFeed
            home.feed.listing = start == .subscribed && app.client?.isAuthenticated != true ? .all : start
            home.feed.sort = AppPrefs.postSort
            await home.feed.reload(using: app.client)
        }
        .onChange(of: app.networkID) {
            // Tor was switched on or off: the old requests were cancelled.
            Task { await home.feed.reload(using: app.client) }
        }
        .onChange(of: app.feedFilterKey) {
            // The account finished loading, or a setting changed what feeds should hold.
            Task { await home.feed.reload(using: app.client) }
        }
    }

    /// Home tapped again: to the top, or, already there, fresh posts.
    private func scrollToTop() {
        guard scrollOffset > 1 else {
            Task { await home.feed.reload(using: app.client) }
            return
        }
        withAnimation(.snappy) { position.scrollTo(edge: .top) }
        // Posts above are measured as they come into view, so a long way down the first
        // jump can stop short of the top. Finish it once they have been.
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            if scrollOffset > 1 { withAnimation(.snappy) { position.scrollTo(edge: .top) } }
        }
    }

    private var availableListings: [ListingType] {
        app.activeAccount?.isGuest == false ? ListingType.allCases : [.local, .all]
    }

    /// The header, and above it a strip behind the status bar that it slides under.
    private var slidingHeader: some View {
        ZStack(alignment: .top) {
            // While reading down only the search bar goes away; the menu and "+" buttons
            // stay, floating over the posts, as in other apps.
            header
                .frame(height: Self.headerHeight)
                .background(Color(.systemBackground).opacity(scroll.isHidden ? 0 : 1))
                .animation(.snappy(duration: 0.25), value: scroll.isHidden)

            Color.clear
                .frame(height: 0)
                .background(Color(.systemBackground).ignoresSafeArea(edges: .top))
                .allowsHitTesting(false)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            GlassCircleButton("Menu", size: Self.buttonSize) {
                home.isMenuOpen = true
            } content: {
                MenuGlyph()
            }

            // Drawn by hand rather than the system search field, so it can grow features later.
            Button {
                home.path.append(.search)
            } label: {
                HStack(spacing: 8) {
                    // The lemming on its blue in place of the magnifying glass, sitting in
                    // the bar's rounded end: 4 points from its edge all round.
                    Image("LemmingBadge")
                        .resizable()
                        .interpolation(.high)
                        .frame(width: Self.buttonSize - 8, height: Self.buttonSize - 8)
                        .accessibilityHidden(true)
                    Text("Search Lemmy")
                    Spacer(minLength: 0)
                }
                .font(.body)
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
                .padding(.trailing, 14)
                .frame(height: Self.buttonSize)
                .background(Color(.secondarySystemBackground), in: Capsule())
                .overlay(Capsule().strokeBorder(Color(.separator), lineWidth: 1))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Search Lemmy")
            .opacity(scroll.isHidden ? 0 : 1)
            .scaleEffect(scroll.isHidden ? 0.92 : 1)
            .allowsHitTesting(!scroll.isHidden)
            .accessibilityHidden(scroll.isHidden)

            GlassIconButton("New post", systemImage: "plus", size: Self.buttonSize) {
                if app.requireSignIn() { home.isComposing = true }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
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

/// Decides when the Home header hides: after reading down a little, and back after
/// scrolling up a little. Near the top it always shows.
struct HeaderScrollTracker {
    static let distance: CGFloat = 24

    private(set) var isHidden = false
    private var anchor: CGFloat = 0

    mutating func update(offset: CGFloat, headerHeight: CGFloat) {
        if offset <= headerHeight {
            isHidden = false
            anchor = offset
        } else if isHidden {
            if offset > anchor {
                anchor = offset
            } else if anchor - offset > Self.distance {
                isHidden = false
                anchor = offset
            }
        } else {
            if offset < anchor {
                anchor = offset
            } else if offset - anchor > Self.distance {
                isHidden = true
                anchor = offset
            }
        }
    }
}
