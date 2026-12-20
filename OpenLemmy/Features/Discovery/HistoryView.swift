import SwiftUI
import OpenLemmyKit

/// What you voted on, hid and read. Hidden and read lists need Lemmy 1.0 or later.
struct HistoryView: View {
    enum Kind: Hashable, CaseIterable {
        case upvoted, downvoted, hidden, read

        var title: LocalizedStringKey {
            switch self {
            case .upvoted: "Upvoted"
            case .downvoted: "Downvoted"
            case .hidden: "Hidden"
            case .read: "Read"
            }
        }
    }

    enum Content: Hashable { case posts, comments }

    @Environment(AppModel.self) private var app
    @State private var kind: Kind = .upvoted
    @State private var content: Content = .posts

    private var kinds: [Kind] {
        app.client?.hasReadAndHiddenHistory == true ? Kind.allCases : [.upvoted, .downvoted]
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Picker("Show", selection: $kind) {
                    ForEach(kinds, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                if kind == .upvoted || kind == .downvoted {
                    Picker("Content", selection: $content) {
                        Text("Posts").tag(Content.posts)
                        Text("Comments").tag(Content.comments)
                    }
                    .pickerStyle(.segmented)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            // A fresh list for every choice, so each starts at the top with its own pages.
            switch (kind, content) {
            case (.upvoted, .posts): HistoryPosts { try await $0.votedPosts(.upvoted, cursor: $1) }.id("up-posts")
            case (.downvoted, .posts): HistoryPosts { try await $0.votedPosts(.downvoted, cursor: $1) }.id("down-posts")
            case (.upvoted, .comments): HistoryComments { try await $0.votedComments(.upvoted, cursor: $1) }.id("up-comments")
            case (.downvoted, .comments): HistoryComments { try await $0.votedComments(.downvoted, cursor: $1) }.id("down-comments")
            case (.hidden, _):
                HistoryPosts(emptyTitle: "Nothing hidden", emptyImage: "eye.slash") { try await $0.hiddenPosts(cursor: $1) }.id("hidden")
            case (.read, _):
                HistoryPosts(emptyTitle: "Nothing read yet", emptyImage: "envelope.open") { try await $0.readPosts(cursor: $1) }.id("read")
            }
        }
        .navigationTitle("Activity")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct HistoryPosts: View {
    var emptyTitle: LocalizedStringKey = "Nothing here yet"
    var emptyImage = "clock"
    @Environment(AppModel.self) private var app
    @State private var feed: FeedModel

    init(emptyTitle: LocalizedStringKey = "Nothing here yet", emptyImage: String = "clock", loader: @escaping FeedModel.Loader) {
        self.emptyTitle = emptyTitle
        self.emptyImage = emptyImage
        _feed = State(initialValue: FeedModel(loader: loader))
    }

    var body: some View {
        PostListView(feed: feed, emptyTitle: emptyTitle, emptyImage: emptyImage) { EmptyView() }
            .task { if feed.posts.isEmpty { await feed.reload(using: app.client) } }
    }
}

private struct HistoryComments: View {
    @Environment(AppModel.self) private var app
    @State private var comments: CommentPageModel

    init(loader: @escaping CommentPageModel.Loader) {
        _comments = State(initialValue: CommentPageModel(loader: loader))
    }

    var body: some View {
        List {
            ForEach(comments.comments) { comment in
                NavigationLink(value: HomeRoute.commentThread(comment)) {
                    ProfileCommentRow(comment: comment)
                }
                .task { await comments.loadMoreIfNeeded(current: comment, using: app.client) }
            }
            if comments.isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            } else if let error = comments.error {
                Text(error).foregroundStyle(.secondary)
            } else if comments.comments.isEmpty, comments.hasLoaded {
                ContentUnavailableView("Nothing here yet", systemImage: "clock")
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .refreshable { await comments.reload(using: app.client) }
        .task { if !comments.hasLoaded { await comments.reload(using: app.client) } }
    }
}
