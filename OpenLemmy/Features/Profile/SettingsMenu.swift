import SwiftUI
import OpenLemmyKit

/// Opens from the gear on the You tab: your stuff, your account, the app.
struct SettingsMenu: View {
    let onEditProfile: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var path: [HomeRoute] = []
    @State private var browserLink: URL?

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
                            Label("Activity", systemImage: "clock.arrow.circlepath")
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
                Section {
                    NavigationLink {
                        AccountPreferencesView(page: .content)
                    } label: {
                        Label("Content", systemImage: "rectangle.stack")
                    }
                    if app.activeAccount != nil {
                        NavigationLink {
                            AccountPreferencesView(page: .account)
                        } label: {
                            Label("Account", systemImage: "person.crop.circle")
                        }
                    }
                    if isSignedIn {
                        NavigationLink {
                            AccountPreferencesView(page: .notifications)
                        } label: {
                            Label("Notifications", systemImage: "bell")
                        }
                    }
                    NavigationLink {
                        AccountPreferencesView(page: .privacy)
                    } label: {
                        Label("Privacy", systemImage: "hand.raised")
                    }
                    NavigationLink {
                        TorSettingsView()
                    } label: {
                        LabeledContent {
                            Text(app.tor.isEnabled ? "On" : "Off")
                        } label: {
                            Label { Text("Tor") } icon: { TorOnionIcon() }
                        }
                    }
                    NavigationLink {
                        AppSettingsView()
                    } label: {
                        Label("App", systemImage: "gearshape")
                    }
                }
                Section {
                    NavigationLink {
                        AboutView()
                    } label: {
                        Label("About OpenLemmy", systemImage: "info.circle")
                    }
                    ForEach(ProjectDocuments.Document.allCases, id: \.self) { document in
                        NavigationLink {
                            ProjectDocumentView(document: document)
                        } label: {
                            Label(document.title, systemImage: document.systemImage)
                        }
                    }
                }
                Section {
                    Button {
                        browserLink = AppLinks.bugReport
                    } label: {
                        Label("Report a bug", systemImage: "ladybug")
                    }
                    Button {
                        browserLink = AppLinks.discussions
                    } label: {
                        Label("Ideas and questions", systemImage: "bubble.left.and.bubble.right")
                    }
                } footer: {
                    Text("These open on GitHub, where everything is public. Leave out passwords and anything private.")
                }
                Section {
                    Button {
                        browserLink = AppLinks.github
                    } label: {
                        Image("GitHubMark")
                            .renderingMode(.template)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 30, height: 30)
                            .foregroundStyle(.secondary)
                            .padding(8)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("OpenLemmy on GitHub")
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
            }
            .browserLinks($browserLink)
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
        .plainSheet()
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
                            .listRowSeparator(.hidden)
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
