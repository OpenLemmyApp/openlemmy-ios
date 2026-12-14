import Foundation
import Observation
import OpenLemmyKit

/// Where the Home tab can navigate to.
enum HomeRoute: Hashable {
    case post(Post)
    /// A post known only by id, for example from a comment on a profile.
    case postID(Int)
    case community(Community)
    case person(Person)
    /// Private messages with one person.
    case conversation(Person)
    case search
    /// Search limited to one community's posts.
    case communitySearch(Community)
}

/// State shared by the Home tab, the side menu and the tab bar.
@MainActor
@Observable
final class HomeModel {
    enum AppTab: Hashable {
        case home, inbox, you
    }

    var selectedTab: AppTab = .home
    var path: [HomeRoute] = []
    var isMenuOpen = false
    var isComposing = false
    let feed = FeedModel()

    /// The last post changed in a detail view, so other lists can pick up the new state.
    private(set) var updatedPost: Post?

    func postChanged(_ post: Post) {
        feed.replace(post)
        updatedPost = post
    }

    /// Opens a route on Home from anywhere, for example from the side menu.
    func open(_ route: HomeRoute) {
        selectedTab = .home
        path.append(route)
        isMenuOpen = false
    }

    func showFeed(_ listing: ListingType, using client: (any LemmyClient)?) {
        selectedTab = .home
        path = []
        isMenuOpen = false
        guard feed.listing != listing else { return }
        feed.listing = listing
        Task { await feed.reload(using: client) }
    }
}
