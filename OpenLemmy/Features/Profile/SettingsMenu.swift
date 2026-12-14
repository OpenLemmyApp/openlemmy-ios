import SwiftUI
import OpenLemmyKit

/// Opens from the gear on the You tab: your stuff, your account, the app.
struct SettingsMenu: View {
    let onEditProfile: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var path: [HomeRoute] = []
    @AppStorage(DeleteChoices.alwaysEraseKey) private var alwaysErase = false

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
                            DeletedContentView()
                        } label: {
                            Label("Recently deleted", systemImage: "trash")
                        }
                        Button(action: onEditProfile) {
                            Label("Edit profile", systemImage: "person.text.rectangle")
                        }
                        .tint(.primary)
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
                    NavigationLink {
                        AccountSettingsView()
                    } label: {
                        Label("Account settings", systemImage: "person.badge.key")
                    }
                }
                Section {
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
                        NavigationLink(value: HomeRoute.postID(comment.postID)) {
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
