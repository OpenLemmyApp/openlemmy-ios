import SwiftUI
import OpenLemmyKit

struct FeedView: View {
    @Environment(AppModel.self) private var app
    @State private var feed = FeedModel()
    @State private var path: [Post] = []
    @State private var isComposing = false

    var body: some View {
        NavigationStack(path: $path) {
            List {
                ForEach(feed.posts) { post in
                    ZStack {
                        NavigationLink(value: post) { EmptyView() }.opacity(0)
                        PostCard(
                            post: post,
                            blurNSFW: app.blurNSFW,
                            onVote: { vote in
                                if app.requireSignIn() { Task { await feed.vote(post, vote, using: app.client) } }
                            },
                            onSave: {
                                if app.requireSignIn() { Task { await feed.toggleSave(post, using: app.client) } }
                            }
                        )
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .task { await feed.loadMoreIfNeeded(current: post, using: app.client) }
                }

                if feed.isLoading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowSeparator(.hidden)
                        .padding()
                } else if feed.posts.isEmpty, let error = feed.error {
                    ContentUnavailableView {
                        Label("Couldn't load posts", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Try again") { Task { await feed.reload(using: app.client) } }
                    }
                    .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .refreshable { await feed.reload(using: app.client) }
            .navigationTitle(feed.listing.title)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Post.self) { post in
                PostDetailView(post: post, onChange: feed.replace)
            }
            .toolbar {
                ToolbarItem(placement: .principal) { listingMenu }
                ToolbarItem(placement: .topBarTrailing) { sortMenu }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if app.requireSignIn() { isComposing = true }
                    } label: {
                        Label("New post", systemImage: "square.and.pencil")
                    }
                }
            }
            .sheet(isPresented: $isComposing) {
                PostComposer { post in path.append(post) }
            }
            .alert(
                "Something went wrong",
                isPresented: Binding(
                    get: { feed.error != nil && !feed.posts.isEmpty },
                    set: { if !$0 { feed.clearError() } }
                ),
                actions: { Button("OK") { feed.clearError() } },
                message: { Text(feed.error ?? "") }
            )
        }
        #if DEBUG
        // Lets the composer be checked in the simulator without an account. Never in release builds.
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("-OpenLemmyDebugComposer") { isComposing = true }
        }
        #endif
        .task(id: app.sessionID) {
            path = []
            if app.activeAccount?.isGuest == false {
                feed.listing = .subscribed
            } else if feed.listing == .subscribed {
                feed.listing = .all
            }
            await feed.reload(using: app.client)
        }
    }

    private var listingMenu: some View {
        Menu {
            Picker("Feed", selection: Binding(
                get: { feed.listing },
                set: { feed.listing = $0; Task { await feed.reload(using: app.client) } }
            )) {
                ForEach(availableListings, id: \.self) { listing in
                    Label(listing.title, systemImage: listing.systemImage).tag(listing)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(feed.listing.title).font(.headline)
                Image(systemName: "chevron.down").font(.caption.bold())
            }
            .foregroundStyle(.primary)
        }
    }

    private var availableListings: [ListingType] {
        app.activeAccount?.isGuest == false ? ListingType.allCases : [.local, .all]
    }

    private var sortMenu: some View {
        Menu {
            ForEach(PostSort.simpleCases, id: \.self) { sort in
                sortButton(sort)
            }
            Menu {
                ForEach(TopWindow.allCases, id: \.self) { window in
                    sortButton(.top(window))
                }
            } label: {
                Label("Top", systemImage: "chart.bar")
            }
        } label: {
            Label("Sort", systemImage: feed.sort.systemImage)
        }
    }

    private func sortButton(_ sort: PostSort) -> some View {
        Button {
            feed.sort = sort
            Task { await feed.reload(using: app.client) }
        } label: {
            if feed.sort == sort {
                Label(sort.title, systemImage: "checkmark")
            } else {
                Label(sort.title, systemImage: sort.systemImage)
            }
        }
    }
}

extension ListingType {
    var title: String {
        switch self {
        case .subscribed: String(localized: "Subscribed")
        case .local: String(localized: "Local")
        case .all: String(localized: "All")
        }
    }

    var systemImage: String {
        switch self {
        case .subscribed: "star"
        case .local: "house"
        case .all: "globe"
        }
    }
}

extension PostSort {
    var title: String {
        switch self {
        case .active: String(localized: "Active")
        case .hot: String(localized: "Hot")
        case .scaled: String(localized: "Scaled")
        case .new: String(localized: "New")
        case .old: String(localized: "Old")
        case .mostComments: String(localized: "Most comments")
        case .newComments: String(localized: "New comments")
        case .controversial: String(localized: "Controversial")
        case let .top(window): window.title
        }
    }

    var systemImage: String {
        switch self {
        case .active: "bolt"
        case .hot: "flame"
        case .scaled: "scalemass"
        case .new: "sparkles"
        case .old: "clock.arrow.circlepath"
        case .mostComments: "bubble.left.and.bubble.right"
        case .newComments: "text.bubble"
        case .controversial: "bolt.horizontal"
        case .top: "chart.bar"
        }
    }
}

extension TopWindow {
    var title: String {
        switch self {
        case .hour: String(localized: "Top: past hour")
        case .sixHours: String(localized: "Top: 6 hours")
        case .twelveHours: String(localized: "Top: 12 hours")
        case .day: String(localized: "Top: today")
        case .week: String(localized: "Top: this week")
        case .month: String(localized: "Top: this month")
        case .threeMonths: String(localized: "Top: 3 months")
        case .sixMonths: String(localized: "Top: 6 months")
        case .nineMonths: String(localized: "Top: 9 months")
        case .year: String(localized: "Top: this year")
        case .all: String(localized: "Top: all time")
        }
    }
}
