import Foundation
import Observation
import OpenLemmyKit

@MainActor
@Observable
final class ProfileModel {
    enum Tab: Hashable, CaseIterable {
        case posts, comments, about
    }

    let personID: Int
    private(set) var profile: PersonProfile?
    private(set) var error: String?
    var tab: Tab = .posts
    /// Set to open the note editor.
    var editingNote: PersonNoteTarget?
    let posts: FeedModel
    let comments: CommentPageModel

    init(personID: Int) {
        self.personID = personID
        // Lemmy shows people their own deleted posts and comments; a profile leaves them out,
        // as the counts do. (A page made only of deleted items ends the list early: rare enough.)
        posts = FeedModel { client, cursor in
            var page = try await client.personPosts(id: personID, cursor: cursor)
            page.items.removeAll(where: \.isDeleted)
            return page
        }
        comments = CommentPageModel { client, cursor in
            var page = try await client.personComments(id: personID, cursor: cursor)
            let policy = FeedModel.nsfwPolicySource()
            page.items.removeAll { $0.isDeleted || policy.hides($0) }
            return page
        }
    }

    func load(using client: (any LemmyClient)?) async {
        guard let client else { return }
        error = nil
        async let fresh = client.personProfile(id: personID)
        async let firstPosts: Void = posts.reload(using: client)
        do {
            profile = try await fresh
        } catch {
            self.error = error.shownMessage
        }
        // Awaited after a failure too: leaving early would cancel the posts, and the page
        // would say "cancelled" where the real reason belongs.
        await firstPosts
        // Comments load on first view of their tab; after that they reload with the rest.
        if comments.hasLoaded { await comments.reload(using: client) }
    }

    /// Only once the profile is here: a note written over one not seen yet would replace it.
    func editNote() {
        if let person = profile?.person { editingNote = PersonNoteTarget(person: person) }
    }

    func noteSaved(_ note: String?) { profile?.person.note = note }

    /// Keeps the list and the post count in step with a post changed elsewhere.
    func postChanged(_ post: Post) {
        let wasListed = posts.posts.contains { $0.id == post.id }
        posts.replace(post)
        if post.isDeleted, wasListed, post.creator.id == personID, let count = profile?.postCount, count > 0 {
            profile?.postCount = count - 1
        }
    }

    func loadTabIfNeeded(using client: (any LemmyClient)?) async {
        if tab == .comments, !comments.hasLoaded, !comments.isLoading {
            await comments.reload(using: client)
        }
    }
}

extension ProfileModel.Tab {
    var title: String {
        switch self {
        case .posts: String(localized: "Posts")
        case .comments: String(localized: "Comments")
        case .about: String(localized: "About")
        }
    }
}
