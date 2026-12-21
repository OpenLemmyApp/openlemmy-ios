import SwiftUI
import OpenLemmyKit

/// Pushes a route onto the surrounding NavigationStack. Used where a NavigationLink would
/// add a list disclosure arrow, such as the author's name inside a feed row.
@MainActor
final class RouteOpener {
    fileprivate var push: (HomeRoute) -> Void = { _ in }

    nonisolated init() {}

    func callAsFunction(_ route: HomeRoute) { push(route) }
}

extension EnvironmentValues {
    @Entry var openRoute = RouteOpener()
    /// The community whose page is showing, if any.
    @Entry var shownCommunityID: Int?
}

private struct RoutesModifier: ViewModifier {
    @Binding var path: [HomeRoute]
    @Environment(AppModel.self) private var app
    // Kept for the life of the stack so rows don't redraw when the path changes.
    @State private var opener = RouteOpener()
    @State private var externalLink: URL?

    func body(content: Content) -> some View {
        let path = $path
        opener.push = { path.wrappedValue.append($0) }
        return content
            .environment(\.openRoute, opener)
            // Content links come from strangers: only the web and email open (see
            // SafeLinks). Links to Lemmy pages open here, in this stack.
            .environment(\.openURL, OpenURLAction { [host = app.activeAccount?.host] url in
                guard let safe = SafeLinks.resolve(url, relativeTo: host) else { return .discarded }
                if LemmyLink.parse(safe) != nil {
                    path.wrappedValue.append(.link(safe))
                    return .handled
                }
                externalLink = safe
                return .handled
            })
            .externalLinks($externalLink)
    }
}

extension View {
    /// Lets any NavigationStack open posts, communities and search.
    func homeRouteDestinations() -> some View {
        navigationDestination(for: HomeRoute.self) { route in
            HomeRouteView(route: route)
        }
    }

    /// Lets views inside a NavigationStack push routes onto `path`.
    func routes(into path: Binding<[HomeRoute]>) -> some View {
        modifier(RoutesModifier(path: path))
    }
}

private struct HomeRouteView: View {
    let route: HomeRoute
    @Environment(HomeModel.self) private var home

    var body: some View {
        switch route {
        case let .post(post):
            PostThreadView(post: post, onChange: home.postChanged)
        case let .feedPost(post, ref):
            PostThreadView(post: post, place: ref.feed.place, onChange: home.postChanged)
        case let .feedMedia(post, ref):
            PostDetailView(post: post, feed: ref.feed, onChange: home.postChanged)
        case let .postID(id):
            PostLoaderView(id: id)
        case let .community(community):
            CommunityView(community: community)
        case let .person(person):
            PersonProfileView(person: person)
        case let .conversation(person):
            ConversationView(person: person)
        case .search:
            SearchView()
        case let .communitySearch(community):
            SearchView(community: community)
        case let .personSearch(person):
            SearchView(person: person)
        case let .document(document):
            ProjectDocumentView(document: document)
        case .unixTime:
            UnixTimeView()
        case .exploreCommunities:
            ExploreCommunitiesView()
        case let .commentThread(comment):
            PostLoaderView(id: comment.postID, focus: comment)
        case let .link(url):
            LemmyLinkView(url: url)
        case let .multiCommunity(multi):
            MultiCommunityView(multi: multi)
        case .multiCommunities:
            MultiCommunitiesView()
        case let .news(topic):
            NewsView(startingTopic: topic)
        case .myTown:
            MyTownView()
        case .myLemming:
            MyLemmingView()
        case .people:
            PeopleView()
        case .instances:
            KnownInstancesView()
        case let .modlog(community):
            ModlogView(community: community)
        case let .reports(community):
            ReportsView(community: community)
        case let .manageCommunity(community):
            ManageCommunityView(community: community)
        case let .moderators(community):
            ModeratorsView(community: community)
        case let .postTags(community):
            PostTagsView(community: community)
        case .joinRequests:
            JoinRequestsView()
        case .admin:
            AdminView()
        case .applications:
            ApplicationsView()
        case .bannedPeople:
            BannedPeopleView()
        case .adminReports:
            AdminReportsView()
        case .siteSettings:
            SiteSettingsView()
        case .taglines:
            TaglinesView()
        case .customEmojis:
            CustomEmojisView()
        case .federation:
            InstanceFederationView()
        case .admins:
            AdminsView()
        case .allMedia:
            InstanceMediaView()
        }
    }
}

/// Loads a post by id, then shows it.
struct PostLoaderView: View {
    let id: Int
    /// Show only this comment's thread.
    var focus: Comment? = nil
    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @State private var post: Post?
    @State private var error: String?

    var body: some View {
        Group {
            if let post {
                PostThreadView(post: post, focus: focus, onChange: home.postChanged)
            } else if let error {
                ContentUnavailableView("Couldn't open this post", systemImage: "exclamationmark.triangle", description: Text(error))
            } else {
                ProgressView()
            }
        }
        .task {
            guard post == nil, let client = app.client else { return }
            do {
                post = try await client.post(id: id)
            } catch {
                self.error = error.shownMessage
            }
        }
    }
}
