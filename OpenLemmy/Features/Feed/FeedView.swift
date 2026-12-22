import SwiftUI
import OpenLemmyKit

/// Posts with paging, pull to refresh, voting and saving. Used by Home and community feeds.
/// Must sit in a NavigationStack that handles `HomeRoute`.
struct PostListView<Header: View>: View {
    let feed: FeedModel
    var emptyTitle: LocalizedStringKey = "No posts yet"
    var emptyImage = "text.page"
    @ViewBuilder let header: () -> Header

    @Environment(AppModel.self) private var app
    @Environment(\.openRoute) private var openRoute

    var body: some View {
        List {
            header()
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)

            ForEach(feed.posts.filter { !app.isHidden($0) }) { post in
                ZStack {
                    NavigationLink(value: HomeRoute.feedPost(post, FeedRef(feed))) { EmptyView() }.opacity(0)
                    PostCard(
                        post: post,
                        blurNSFW: app.nsfw.blurs(post, in: feed.place),
                        onVote: { vote in
                            if app.requireSignIn() { Task { await feed.vote(post, vote, using: app.client) } }
                        },
                        onSave: {
                            if app.requireSignIn() { Task { await feed.toggleSave(post, using: app.client) } }
                        },
                        onOpenMedia: { openRoute(.feedMedia(post, FeedRef(feed))) }
                    )
                }
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .postSwipeActions(
                    post,
                    onVote: { vote in
                        if app.requireSignIn() { Task { await feed.vote(post, vote, using: app.client) } }
                    },
                    onSave: {
                        if app.requireSignIn() { Task { await feed.toggleSave(post, using: app.client) } }
                    },
                    onHide: app.activeAccount?.isGuest == false
                        ? { Task { await feed.hide(post, using: app.client) } }
                        : nil
                )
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
            } else if feed.posts.isEmpty, feed.reachedEnd {
                if feed.isNormalListing, feed.listing == .subscribed {
                    ContentUnavailableView {
                        Label("Your feed is empty", systemImage: "star")
                    } description: {
                        Text("Join communities to see their posts here. Browse everything to find some.")
                    } actions: {
                        Button("Browse All") {
                            feed.listing = .all
                            Task { await feed.reload(using: app.client) }
                        }
                        .buttonStyle(.accentProminent)
                    }
                    .listRowSeparator(.hidden)
                } else if feed.leftOutRead {
                    NoUnreadPostsView()
                        .listRowSeparator(.hidden)
                } else {
                    ContentUnavailableView(emptyTitle, systemImage: emptyImage)
                        .listRowSeparator(.hidden)
                }
            }
        }
        .listStyle(.plain)
        .rowSheets()
        .refreshable { await feed.reload(using: app.client) }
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
}

/// The "All ▾  Hot ▾" chips above a feed.
struct FeedControls: View {
    let feed: FeedModel
    /// Leave empty to hide the listing menu (community feeds).
    var listings: [ListingType] = []

    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 8) {
            if !listings.isEmpty {
                Menu {
                    Picker("Feed", selection: Binding(
                        get: { feed.listing },
                        set: { feed.listing = $0; Task { await feed.reload(using: app.client) } }
                    )) {
                        ForEach(listings, id: \.self) { listing in
                            Label(listing.title, systemImage: listing.systemImage).tag(listing)
                        }
                    }
                } label: {
                    chip(feed.listing.title, systemImage: feed.listing.systemImage)
                }
            }

            Menu {
                ForEach(PostSort.simpleCases, id: \.self) { sortButton($0) }
                Menu {
                    ForEach(TopWindow.allCases, id: \.self) { sortButton(.top($0)) }
                } label: {
                    Label("Top", systemImage: "chart.bar")
                }
            } label: {
                chip(feed.sort.title, systemImage: feed.sort.systemImage)
            }
            Spacer()
        }
        // Inside a List row, controls without their own style turn the row into one button.
        .buttonStyle(.borderless)
        .tint(.primary)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func chip(_ title: String, systemImage: String) -> some View {
        MenuChip(title: title, systemImage: systemImage)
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

/// An empty feed whose posts were all read, with "Hide read posts" on.
struct NoUnreadPostsView: View {
    var body: some View {
        ContentUnavailableView {
            Label("No unread posts", systemImage: "checkmark.circle")
        } description: {
            Text("Posts you've read are hidden. You can show them again under Settings → Content.")
        }
    }
}
