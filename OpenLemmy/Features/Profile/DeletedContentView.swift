import SwiftUI
import OpenLemmyKit

/// Your deleted posts and comments, to restore them or erase their text for good.
///
/// Lemmy's delete only hides: the server keeps the text so you can bring it back, and
/// other instances keep their copies marked deleted. Erasing overwrites the text, which
/// is as far as a user can go (only admins can purge).
struct DeletedContentView: View {
    enum Kind: Hashable { case posts, comments }

    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @State private var kind: Kind = .posts
    @State private var model = DeletedContentModel()
    @State private var erasingPost: Post?
    @State private var erasingComment: Comment?
    @State private var error: String?

    var body: some View {
        List {
            Section {
                Picker("Show", selection: $kind) {
                    Text("Posts").tag(Kind.posts)
                    Text("Comments").tag(Kind.comments)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } footer: {
                Text("Deleted posts and comments are hidden from everyone but you. Restore brings one back. Erase replaces its text with “\(Erased.placeholder)” for good.")
            }

            switch kind {
            case .posts:
                ForEach(model.posts) { post in postRow(post) }
            case .comments:
                ForEach(model.comments) { comment in commentRow(comment) }
            }

            footer
        }
        .navigationTitle("Recently deleted")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.loadIfNeeded(personID: app.me?.person.id, using: app.client) }
        .refreshable { await model.reload(personID: app.me?.person.id, using: app.client) }
        .confirmationDialog("Erase this post for good?", isPresented: present($erasingPost), titleVisibility: .visible, presenting: erasingPost) { post in
            Button("Erase", role: .destructive) { run { try await model.erase(post, using: app.client) } }
        } message: { _ in
            Text("Its title, text and link are replaced, here and on other instances that follow the change. This can't be undone. Images you uploaded stay on the server.")
        }
        .confirmationDialog("Erase this comment for good?", isPresented: present($erasingComment), titleVisibility: .visible, presenting: erasingComment) { comment in
            Button("Erase", role: .destructive) { run { try await model.erase(comment, using: app.client) } }
        } message: { _ in
            Text("Its text is replaced, here and on other instances that follow the change. This can't be undone.")
        }
        .alert("Something went wrong", isPresented: present($error)) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    // MARK: Rows

    private func postRow(_ post: Post) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(post.title)
                .font(.headline)
                .foregroundStyle(post.isErased ? .secondary : .primary)
                .lineLimit(2)
            Text(verbatim: "c/\(post.community.fullName) · \(post.published.shortAge)")
                .font(.caption)
                .foregroundStyle(.secondary)
            actions(isErased: post.isErased, erasedNote: "Text erased. The empty post stays on the server, deleted; only “\(Erased.placeholder)” is left.", isBusy: model.busy.contains(post.id)) {
                run {
                    let restored = try await model.restore(post, using: app.client)
                    home.postChanged(restored)
                }
            } onErase: {
                erasingPost = post
            }
        }
        .padding(.vertical, 4)
    }

    private func commentRow(_ comment: Comment) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // Lemmy keeps a deleted comment's text but does not send it, even to its author.
            let isHidden = comment.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            Text(comment.isErased ? Erased.placeholder
                 : isHidden ? String(localized: "The server hides the text while it's deleted")
                 : comment.content.markdownPreview)
                .font(.subheadline)
                .italic(isHidden && !comment.isErased)
                .foregroundStyle(comment.isErased || isHidden ? .secondary : .primary)
                .lineLimit(3)
            Text(verbatim: [comment.context?.postTitle, comment.context?.community.map { "c/\($0.fullName)" }, comment.published.shortAge]
                .compactMap { $0 }.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            actions(isErased: comment.isErased, erasedNote: "Text erased. The empty comment stays on the server, deleted; only “\(Erased.placeholder)” is left.", isBusy: model.busy.contains(comment.id)) {
                run { try await model.restore(comment, using: app.client) }
            } onErase: {
                erasingComment = comment
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func actions(isErased: Bool, erasedNote: LocalizedStringKey, isBusy: Bool, onRestore: @escaping () -> Void, onErase: @escaping () -> Void) -> some View {
        if isBusy {
            ProgressView()
        } else if isErased {
            Label(erasedNote, systemImage: "eraser")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            HStack(spacing: 8) {
                Button("Restore", systemImage: "arrow.uturn.backward", action: onRestore)
                    .buttonStyle(.bordered)
                Button("Erase", systemImage: "trash.slash", role: .destructive, action: onErase)
                    .buttonStyle(.bordered)
                    .tint(.red)
            }
            .controlSize(.small)
            .buttonBorderShape(.capsule)
        }
    }

    @ViewBuilder
    private var footer: some View {
        let isEmpty = kind == .posts ? model.posts.isEmpty : model.comments.isEmpty
        if model.isLoading {
            ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
        } else if let failure = model.error {
            Text(failure).font(.footnote).foregroundStyle(.secondary)
        } else if !model.isFinished {
            Button("Look further back") {
                Task { await model.loadMore(personID: app.me?.person.id, using: app.client) }
            }
        } else if isEmpty {
            ContentUnavailableView(
                kind == .posts ? "No deleted posts" : "No deleted comments",
                systemImage: "trash"
            )
            .listRowBackground(Color.clear)
        }
    }

    // MARK: Helpers

    private func run(_ action: @escaping () async throws -> Void) {
        Task {
            do { try await action() } catch { self.error = error.localizedDescription }
        }
    }

    private func present<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }
}

// MARK: - Model

@MainActor
@Observable
final class DeletedContentModel {
    private(set) var posts: [Post] = []
    private(set) var comments: [Comment] = []
    private(set) var isLoading = false
    private(set) var isFinished = false
    private(set) var error: String?
    private(set) var busy: Set<Int> = []
    private var postCursor: String?
    private var commentCursor: String?
    private var postsDone = false
    private var commentsDone = false
    private var hasLoaded = false

    /// Lemmy has no list of deleted items, so this reads your profile page by page and
    /// keeps the deleted ones. A batch stops after this many pages.
    private static let pagesPerBatch = 10

    func loadIfNeeded(personID: Int?, using client: (any LemmyClient)?) async {
        guard !hasLoaded else { return }
        await reload(personID: personID, using: client)
    }

    func reload(personID: Int?, using client: (any LemmyClient)?) async {
        posts = []
        comments = []
        postCursor = nil
        commentCursor = nil
        postsDone = false
        commentsDone = false
        isFinished = false
        hasLoaded = true
        await loadMore(personID: personID, using: client)
    }

    func loadMore(personID: Int?, using client: (any LemmyClient)?) async {
        guard let personID, let client, !isLoading, !isFinished else { return }
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            for _ in 0..<Self.pagesPerBatch {
                // Posts and comments page separately (v4 gives each its own cursor).
                if !postsDone {
                    let page = try await client.personPosts(id: personID, cursor: postCursor)
                    posts += page.items.filter { $0.isDeleted && !$0.isRemoved }
                    postCursor = page.nextCursor
                    postsDone = page.nextCursor == nil || page.items.isEmpty
                }
                if !commentsDone {
                    let page = try await client.personComments(id: personID, cursor: commentCursor)
                    comments += page.items.filter { $0.isDeleted && !$0.isRemoved }
                    commentCursor = page.nextCursor
                    commentsDone = page.nextCursor == nil || page.items.isEmpty
                }
                if postsDone && commentsDone {
                    isFinished = true
                    return
                }
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func restore(_ post: Post, using client: (any LemmyClient)?) async throws -> Post {
        guard let client else { throw LemmyError.notLoggedIn }
        busy.insert(post.id)
        defer { busy.remove(post.id) }
        let restored = try await client.deletePost(id: post.id, false)
        posts.removeAll { $0.id == post.id }
        return restored
    }

    func restore(_ comment: Comment, using client: (any LemmyClient)?) async throws {
        guard let client else { throw LemmyError.notLoggedIn }
        busy.insert(comment.id)
        defer { busy.remove(comment.id) }
        _ = try await client.deleteComment(id: comment.id, false)
        comments.removeAll { $0.id == comment.id }
    }

    func erase(_ post: Post, using client: (any LemmyClient)?) async throws {
        guard let client else { throw LemmyError.notLoggedIn }
        busy.insert(post.id)
        defer { busy.remove(post.id) }
        let erased = try await client.erasePost(post)
        if let index = posts.firstIndex(where: { $0.id == post.id }) { posts[index] = erased }
    }

    func erase(_ comment: Comment, using client: (any LemmyClient)?) async throws {
        guard let client else { throw LemmyError.notLoggedIn }
        busy.insert(comment.id)
        defer { busy.remove(comment.id) }
        let erased = try await client.eraseComment(comment)
        if let index = comments.firstIndex(where: { $0.id == comment.id }) { comments[index] = erased }
    }
}
