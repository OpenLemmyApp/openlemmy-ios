import Foundation
import Observation
import OpenLemmyKit

/// Where the Home tab can navigate to.
enum HomeRoute: Hashable {
    case post(Post)
    /// A post opened from a list; its page moves on through the list's other posts.
    case feedPost(Post, FeedRef)
    /// A post's picture or video big, paging through the list's other media.
    case feedMedia(Post, FeedRef)
    /// A post known only by id, for example from a comment on a profile.
    case postID(Int)
    case community(Community)
    case person(Person)
    /// Private messages with one person.
    case conversation(Person)
    case search
    /// Search limited to one community's posts.
    case communitySearch(Community)
    /// Search what one person wrote.
    case personSearch(Person)
    /// The privacy policy, terms or acknowledgements, from the repository.
    case document(ProjectDocuments.Document)
    /// The side menu's hidden page.
    case unixTime
    /// The directory of communities, to find new ones.
    case exploreCommunities
    /// A comment with its replies, inside its post.
    case commentThread(Comment)
    /// A Lemmy link from a post or comment, opened in the app.
    case link(URL)
    case multiCommunity(MultiCommunity)
    case multiCommunities
    /// Well-known news communities by topic, in one feed each.
    case news(NewsTopic?)
    /// The user's town: its clock, weather and communities.
    case myTown
    /// The user's own lemming, made from parts.
    case myLemming
    case people
    case instances
    /// The moderation log, of one community or the whole instance.
    case modlog(Community?)
    /// What people reported, in one community or all you moderate.
    case reports(Community?)
    case manageCommunity(Community)
    case moderators(Community)
    /// The tags a community's posts can carry (Lemmy 1.0 and later).
    case postTags(Community)
    /// People asking to join the private communities you moderate (Lemmy 1.0 and later).
    case joinRequests
    /// Running the instance: the admin's tools.
    case admin
    /// Sign-up applications waiting for an admin.
    case applications
    case bannedPeople
    /// Reports about private messages and communities.
    case adminReports
    case siteSettings
    case taglines
    case customEmojis
    case federation
    case admins
    case allMedia
}

/// State shared by the Home tab, the side menu and the tab bar.
@MainActor
@Observable
final class HomeModel {
    enum AppTab: Hashable {
        case home, messages, inbox, you
    }

    var selectedTab: AppTab = .home
    /// A short message shown over the app for a moment, such as "Saved to Photos".
    var notice: String?
    var path: [HomeRoute] = []
    var isMenuOpen = false
    var isComposing = false
    /// Briefly true to bring a shrunken tab bar back. The system only grows it again at
    /// the top of a list or on a tap; other apps grow it as soon as you scroll up.
    private(set) var holdsTabBarOpen = false
    let feed = FeedModel()

    /// Goes up when Home is tapped again while it shows the feed, so the feed goes to its top.
    private(set) var scrollToTopRequests = 0

    /// Home tapped while already on Home: back to the feed if a page is open over it,
    /// otherwise to the top of the feed.
    func homeTappedAgain() {
        if path.isEmpty { scrollToTopRequests += 1 } else { path = [] }
    }

    func showTabBar() {
        guard !holdsTabBarOpen else { return }
        holdsTabBarOpen = true
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            holdsTabBarOpen = false
        }
    }

    /// The last post changed in a detail view, so other lists can pick up the new state.
    private(set) var updatedPost: Post?
    /// Goes up when something is restored from Recently deleted, so your profile reloads
    /// (restored items were left out of it while deleted).
    private(set) var restoredContent = 0

    func contentRestored() { restoredContent += 1 }

    func postChanged(_ post: Post) {
        feed.replace(post)
        updatedPost = post
    }

    /// The last comment a moderator changed, and the last ban, for the pages showing them.
    private(set) var updatedComment: Comment?
    private(set) var updatedBan: CommunityBan?
    /// Goes up when a community's details change, so its page reads them again.
    private(set) var communityChanges = 0

    func commentChanged(_ comment: Comment) { updatedComment = comment }
    func banChanged(_ ban: CommunityBan) {
        feed.apply(ban)
        updatedBan = ban
    }
    func communityChanged() { communityChanges += 1 }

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
