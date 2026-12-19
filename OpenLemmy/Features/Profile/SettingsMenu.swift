import SwiftUI
import OpenLemmyKit

/// Opens from the gear on the You tab: your stuff, your account, the app.
struct SettingsMenu: View {
    let onEditProfile: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var path: [HomeRoute] = []
    @AppStorage(DeleteChoices.alwaysEraseKey) private var alwaysErase = false
    @AppStorage(FeedModel.hideReadKey) private var hideRead = false

    private var isSignedIn: Bool { app.activeAccount?.isGuest == false }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if isSignedIn {
                    Section {
                        NavigationLink {
                            SavedView()
                        } label: {
                            Label("Saved", systemImage: "bookmark")
                        }
                        NavigationLink {
                            HistoryView()
                        } label: {
                            Label("History", systemImage: "clock.arrow.circlepath")
                        }
                        NavigationLink {
                            DeletedContentView()
                        } label: {
                            Label("Recently deleted", systemImage: "trash")
                        }
                        NavigationLink {
                            DraftsView()
                        } label: {
                            Label("Drafts", systemImage: "doc.text")
                        }
                        NavigationLink {
                            UploadsView()
                        } label: {
                            Label("My uploads", systemImage: "photo.on.rectangle")
                        }
                        Button(action: onEditProfile) {
                            Label("Edit profile", systemImage: "person.text.rectangle")
                        }
                        .tint(.primary)
                    }
                }
                if isSignedIn {
                    Section {
                        Toggle(isOn: $hideRead) {
                            Label("Hide read posts", systemImage: "eye.slash")
                        }
                    } header: {
                        Text("Feeds")
                    } footer: {
                        if app.client?.hasReadAndHiddenHistory == true {
                            Text("Posts you have opened or marked as read are left out of your feeds the next time they load. Hidden posts never show in feeds; find them again under History.")
                        } else {
                            Text("Posts you have opened or marked as read are left out of your feeds the next time they load. Hidden posts never show in feeds. This instance's Lemmy version can't list them, so to unhide one, find it through search or a link.")
                        }
                    }
                }
                if isSignedIn {
                    Section {
                        Toggle(isOn: $alwaysErase) {
                            Label("Always erase when deleting", systemImage: "eraser")
                        }
                    } header: {
                        Text("Privacy")
                    } footer: {
                        Text("Lemmy keeps what you delete so it can be restored. With this on, Delete first replaces the text with “\(Erased.placeholder)”, so nothing readable is kept. Erased posts can't be restored.")
                    }
                }
                Section {
                    if isSignedIn {
                        NavigationLink {
                            AccountPreferencesView()
                        } label: {
                            Label("Content and account", systemImage: "slider.horizontal.3")
                        }
                    }
                    NavigationLink {
                        AccountSettingsView()
                    } label: {
                        Label("Account settings", systemImage: "person.badge.key")
                    }
                }
                Section {
                    NavigationLink {
                        AppSettingsView()
                    } label: {
                        Label("App settings", systemImage: "gearshape")
                    }
                    NavigationLink {
                        TorSettingsView()
                    } label: {
                        LabeledContent {
                            Text(app.tor.isEnabled ? "On" : "Off")
                        } label: {
                            Label("Tor", systemImage: "network.badge.shield.half.filled")
                        }
                    }
                    NavigationLink {
                        AboutView()
                    } label: {
                        Label("About OpenLemmy", systemImage: "info.circle")
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .homeRouteDestinations()
        }
        .routes(into: $path)
    }
}

/// Your saved posts and comments.
struct SavedView: View {
    enum Kind: Hashable { case posts, comments }

    @Environment(AppModel.self) private var app
    @State private var kind: Kind = .posts
    @State private var posts: FeedModel
    @State private var comments: CommentPageModel

    init() {
        _posts = State(initialValue: FeedModel { client, cursor in try await client.savedPosts(cursor: cursor) })
        _comments = State(initialValue: CommentPageModel { client, cursor in try await client.savedComments(cursor: cursor) })
    }

    var body: some View {
        Group {
            switch kind {
            case .posts:
                PostListView(feed: posts, emptyTitle: "No saved posts", emptyImage: "bookmark") { EmptyView() }
            case .comments:
                List {
                    ForEach(comments.comments) { comment in
                        NavigationLink(value: HomeRoute.commentThread(comment)) {
                            ProfileCommentRow(comment: comment)
                        }
                        .task { await comments.loadMoreIfNeeded(current: comment, using: app.client) }
                    }
                    if comments.isLoading {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    } else if comments.comments.isEmpty, comments.hasLoaded {
                        ContentUnavailableView("No saved comments", systemImage: "bookmark")
                    } else if let error = comments.error {
                        Text(error).foregroundStyle(.secondary)
                    }
                }
                .listStyle(.plain)
                .refreshable { await comments.reload(using: app.client) }
            }
        }
        .navigationTitle("Saved")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Show", selection: $kind) {
                    Text("Posts").tag(Kind.posts)
                    Text("Comments").tag(Kind.comments)
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
            }
        }
        .task(id: kind) {
            switch kind {
            case .posts: if posts.posts.isEmpty { await posts.reload(using: app.client) }
            case .comments: if !comments.hasLoaded { await comments.reload(using: app.client) }
            }
        }
    }
}
