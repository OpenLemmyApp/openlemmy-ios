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
    let posts: FeedModel
    let comments: CommentPageModel

    init(personID: Int) {
        self.personID = personID
        posts = FeedModel { client, cursor in try await client.personPosts(id: personID, cursor: cursor) }
        comments = CommentPageModel { client, cursor in try await client.personComments(id: personID, cursor: cursor) }
    }

    func load(using client: (any LemmyClient)?) async {
        guard let client else { return }
        error = nil
        do {
            async let fresh = client.personProfile(id: personID)
            async let firstPosts: Void = posts.reload(using: client)
            profile = try await fresh
            await firstPosts
        } catch {
            self.error = error.localizedDescription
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
