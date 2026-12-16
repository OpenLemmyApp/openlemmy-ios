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
    @State private var restoringErasedPost: Post?
    @State private var restoringErasedComment: Comment?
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
                Text("Deleted posts and comments are hidden from everyone but you. Restore brings one back. Erase replaces its text with “\(Erased.placeholder)”: the old text is gone for good, but the empty post or comment can still be restored.")
            }

            switch kind {
            case .posts:
                ForEach(model.posts) { post in postRow(post) }
                if !model.removedPosts.isEmpty {
                    Section {
                        ForEach(model.removedPosts) { post in removedPostRow(post) }
                    } header: {
                        Text("Removed by moderators")
                    } footer: {
                        Text("A moderator or admin took these down. Only they can bring one back, so there is no Restore here.")
                    }
                }
            case .comments:
                ForEach(model.comments) { comment in commentRow(comment) }
                if !model.removedComments.isEmpty {
                    Section {
                        ForEach(model.removedComments) { comment in removedCommentRow(comment) }
                    } header: {
                        Text("Removed by moderators")
                    } footer: {
                        Text("A moderator or admin took these down. Only they can bring one back, so there is no Restore here.")
                    }
                }
            }

            footer
        }
        .navigationTitle("Recently deleted")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.loadIfNeeded(personID: app.myPersonID, accountID: app.activeAccount?.id, using: app.client) }
        .refreshable { await model.reload(personID: app.myPersonID, accountID: app.activeAccount?.id, using: app.client) }
        .confirmationDialog("Erase this post for good?", isPresented: present($erasingPost), titleVisibility: .visible, presenting: erasingPost) { post in
            Button("Erase", role: .destructive) { run { try await model.erase(post, using: app.client) } }
        } message: { _ in
            Text("Its title, text and link are replaced, here and on other instances that follow the change. The old text can't be brought back. Images you uploaded stay on the server; delete them under My uploads.")
        }
        .confirmationDialog("Erase this comment for good?", isPresented: present($erasingComment), titleVisibility: .visible, presenting: erasingComment) { comment in
            Button("Erase", role: .destructive) { run { try await model.erase(comment, accountID: app.activeAccount?.id, using: app.client) } }
        } message: { _ in
            Text("Its text is replaced, here and on other instances that follow the change. The old text can't be brought back.")
        }
        .confirmationDialog("Restore the erased post?", isPresented: present($restoringErasedPost), titleVisibility: .visible, presenting: restoringErasedPost) { post in
            Button("Restore") { restore(post) }
        } message: { _ in
            Text("It comes back visible to everyone, titled “\(Erased.placeholder)” with no text. You can edit it afterwards. The old text can't be brought back.")
        }
        .confirmationDialog("Restore the erased comment?", isPresented: present($restoringErasedComment), titleVisibility: .visible, presenting: restoringErasedComment) { comment in
            Button("Restore") { restore(comment) }
        } message: { _ in
            Text("It comes back visible to everyone, reading “\(Erased.placeholder)”. You can edit it afterwards. The old text can't be brought back.")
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
            actions(isErased: post.isErased, erasedNote: "Text erased: only “\(Erased.placeholder)” is left. Restoring brings the empty post back.", isBusy: model.busy.contains(post.id)) {
                if post.isErased { restoringErasedPost = post } else { restore(post) }
            } onErase: {
                erasingPost = post
            }
        }
        .padding(.vertical, 4)
    }

    private func commentRow(_ comment: Comment) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // Lemmy keeps a deleted comment's text but does not send it, even to its author.
            let isErased = model.isErased(comment)
            let isHidden = comment.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            Text(isErased ? Erased.placeholder
                 : isHidden ? String(localized: "The server hides the text while it's deleted")
                 : comment.content.markdownPreview)
                .font(.subheadline)
                .italic(isHidden && !isErased)
                .foregroundStyle(isErased || isHidden ? .secondary : .primary)
                .lineLimit(3)
            Text(verbatim: [comment.context?.postTitle, comment.context?.community.map { "c/\($0.fullName)" }, comment.published.shortAge]
                .compactMap { $0 }.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            actions(isErased: isErased, erasedNote: "Text erased: only “\(Erased.placeholder)” is left. Restoring brings the empty comment back.", isBusy: model.busy.contains(comment.id)) {
                if isErased { restoringErasedComment = comment } else { restore(comment) }
            } onErase: {
                erasingComment = comment
            }
        }
        .padding(.vertical, 4)
    }

    // Removed rows only inform: a removal is not yours to undo.

    private func removedPostRow(_ post: Post) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(post.title)
                .font(.headline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Text(verbatim: "c/\(post.community.fullName) · \(post.published.shortAge)")
                .font(.caption)
                .foregroundStyle(.secondary)
            removedNote(alsoDeleted: post.isDeleted)
        }
        .padding(.vertical, 4)
    }

    private func removedCommentRow(_ comment: Comment) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            let isHidden = comment.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            Text(isHidden ? String(localized: "The server hides the text of removed comments") : comment.content.markdownPreview)
                .font(.subheadline)
                .italic(isHidden)
                .foregroundStyle(.secondary)
                .lineLimit(3)
            Text(verbatim: [comment.context?.postTitle, comment.context?.community.map { "c/\($0.fullName)" }, comment.published.shortAge]
                .compactMap { $0 }.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            removedNote(alsoDeleted: comment.isDeleted)
        }
        .padding(.vertical, 4)
    }

    private func removedNote(alsoDeleted: Bool) -> some View {
        Label(
            alsoDeleted ? "Removed by a moderator. You had deleted it too." : "Removed by a moderator.",
            systemImage: "shield.slash"
        )
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func actions(isErased: Bool, erasedNote: LocalizedStringKey, isBusy: Bool, onRestore: @escaping () -> Void, onErase: @escaping () -> Void) -> some View {
        if isBusy {
            ProgressView()
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if isErased {
                    Label(erasedNote, systemImage: "eraser")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    Button("Restore", systemImage: "arrow.uturn.backward", action: onRestore)
                        .buttonStyle(.bordered)
                    if !isErased {
                        Button("Erase", systemImage: "trash.slash", role: .destructive, action: onErase)
                            .buttonStyle(.bordered)
                            .tint(.red)
                    }
                }
                .controlSize(.small)
                .buttonBorderShape(.capsule)
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        let isEmpty = kind == .posts
            ? model.posts.isEmpty && model.removedPosts.isEmpty
            : model.comments.isEmpty && model.removedComments.isEmpty
        if model.isLoading {
            ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
        } else if let failure = model.error {
            Text(failure).font(.footnote).foregroundStyle(.secondary)
        } else if !model.isFinished {
            Button("Look further back") {
                Task { await model.loadMore(personID: app.myPersonID, using: app.client) }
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

    private func restore(_ post: Post) {
        run {
            let restored = try await model.restore(post, using: app.client)
            home.postChanged(restored)
            home.contentRestored()
        }
    }

    private func restore(_ comment: Comment) {
        run {
            try await model.restore(comment, accountID: app.activeAccount?.id, using: app.client)
            home.contentRestored()
        }
    }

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
    /// Taken down by a moderator or admin (deleted by you as well, or not). Shown apart:
    /// you cannot restore or erase them from here.
    private(set) var removedPosts: [Post] = []
    private(set) var removedComments: [Comment] = []
    private(set) var isLoading = false
    private(set) var isFinished = false
    private(set) var error: String?
    private(set) var busy: Set<Int> = []
    /// Comments this device erased (Lemmy does not say; see `ErasedComments`).
    private(set) var erasedCommentIDs: Set<Int> = []
    private var postCursor: String?
    private var commentCursor: String?
    private var postsDone = false
    private var commentsDone = false
    private var hasLoaded = false

    /// Lemmy has no list of deleted items, so this reads your profile page by page and
    /// keeps the deleted ones. A batch stops after this many pages.
    private static let pagesPerBatch = 10

    func isErased(_ comment: Comment) -> Bool {
        comment.isErased || erasedCommentIDs.contains(comment.id)
    }

    func loadIfNeeded(personID: Int?, accountID: String?, using client: (any LemmyClient)?) async {
        guard !hasLoaded else { return }
        await reload(personID: personID, accountID: accountID, using: client)
    }

    func reload(personID: Int?, accountID: String?, using client: (any LemmyClient)?) async {
        erasedCommentIDs = ErasedComments.ids(for: accountID)
        posts = []
        comments = []
        removedPosts = []
        removedComments = []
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
                    removedPosts += page.items.filter(\.isRemoved)
                    postCursor = page.nextCursor
                    postsDone = page.nextCursor == nil || page.items.isEmpty
                }
                if !commentsDone {
                    let page = try await client.personComments(id: personID, cursor: commentCursor)
                    comments += page.items.filter { $0.isDeleted && !$0.isRemoved }
                    removedComments += page.items.filter(\.isRemoved)
                    commentCursor = page.nextCursor
                    commentsDone = page.nextCursor == nil || page.items.isEmpty
                }
                if postsDone && commentsDone {
                    isFinished = true
                    #if DEBUG
                    showSampleRemovals()
                    #endif
                    return
                }
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    #if DEBUG
    /// -OpenLemmyDebugRemoved shows the oldest deleted post and comment as if a moderator had
    /// removed them, to check the "Removed by moderators" section in the simulator. Never in
    /// release builds, and nothing is sent.
    private func showSampleRemovals() {
        guard ProcessInfo.processInfo.arguments.contains("-OpenLemmyDebugRemoved") else { return }
        if var post = posts.last { post.isRemoved = true; removedPosts.append(post) }
        if var comment = comments.last { comment.isRemoved = true; removedComments.append(comment) }
    }
    #endif

    func restore(_ post: Post, using client: (any LemmyClient)?) async throws -> Post {
        guard let client else { throw LemmyError.notLoggedIn }
        busy.insert(post.id)
        defer { busy.remove(post.id) }
        let restored = try await client.deletePost(id: post.id, false)
        posts.removeAll { $0.id == post.id }
        return restored
    }

    func restore(_ comment: Comment, accountID: String?, using client: (any LemmyClient)?) async throws {
        guard let client else { throw LemmyError.notLoggedIn }
        busy.insert(comment.id)
        defer { busy.remove(comment.id) }
        _ = try await client.deleteComment(id: comment.id, false)
        comments.removeAll { $0.id == comment.id }
        // Once it is back it shows its own text again ("[deleted]" or whatever it is edited to).
        ErasedComments.remove(comment.id, for: accountID)
        erasedCommentIDs.remove(comment.id)
    }

    func erase(_ post: Post, using client: (any LemmyClient)?) async throws {
        guard let client else { throw LemmyError.notLoggedIn }
        busy.insert(post.id)
        defer { busy.remove(post.id) }
        let erased = try await client.erasePost(post)
        if let index = posts.firstIndex(where: { $0.id == post.id }) { posts[index] = erased }
    }

    func erase(_ comment: Comment, accountID: String?, using client: (any LemmyClient)?) async throws {
        guard let client else { throw LemmyError.notLoggedIn }
        busy.insert(comment.id)
        defer { busy.remove(comment.id) }
        let erased = try await client.eraseComment(comment)
        ErasedComments.insert(comment.id, for: accountID)
        erasedCommentIDs.insert(comment.id)
        if let index = comments.firstIndex(where: { $0.id == comment.id }) { comments[index] = erased }
    }
}
