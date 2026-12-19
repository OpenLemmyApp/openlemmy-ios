import SwiftUI
import UIKit
import OpenLemmyKit

/// Opens a link to a Lemmy page in the app: a post, comment, community or person, on this
/// instance or another. Other instances' pages are looked up through this one, so you can
/// vote and reply with your account. Links that turn out not to be Lemmy go to the browser.
struct LemmyLinkView: View {
    let url: URL

    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @State private var state: LoadState = .loading
    @State private var outsideTorLink: URL?

    private enum LoadState {
        case loading
        case post(Post, focus: Comment?)
        case community(Community)
        case person(Person)
        case multi(MultiCommunity)
        case failed(String)
    }

    var body: some View {
        Group {
            switch state {
            case .loading:
                VStack(spacing: 12) {
                    ProgressView()
                    Text(url.host() ?? url.absoluteString).font(.footnote).foregroundStyle(.secondary)
                }
            case let .post(post, focus):
                PostDetailView(post: post, focus: focus, onChange: home.postChanged)
            case let .community(community):
                CommunityView(community: community)
            case let .person(person):
                PersonProfileView(person: person)
            case let .multi(multi):
                MultiCommunityView(multi: multi)
            case let .failed(message):
                ContentUnavailableView {
                    Label("Couldn't open this in the app", systemImage: "link")
                } description: {
                    Text(message)
                } actions: {
                    if SafeLinks.isWebURL(url) {
                        Button("Open in browser") {
                            if app.tor.isEnabled { outsideTorLink = url } else { UIApplication.shared.open(url) }
                        }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .task { if case .loading = state { await load() } }
        .outsideTorLinkDialog($outsideTorLink)
    }

    private func load() async {
        guard let client = app.client, let link = LemmyLink.parse(url) else {
            state = .failed(String(localized: "This doesn't look like a Lemmy link."))
            return
        }
        do {
            state = try await open(link, with: client)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func open(_ link: LemmyLink, with client: any LemmyClient) async throws -> LoadState {
        let isHere = link.host == client.host.lowercased()
        switch link {
        // Ids in a link belong to the instance in the link; only here can they be used as is.
        case let .post(_, id) where isHere:
            return .post(try await client.post(id: id), focus: nil)
        case let .comment(_, id) where isHere:
            let comment = try await client.comment(id: id)
            return .post(try await client.post(id: comment.postID), focus: comment)
        default:
            switch try await client.resolve(link.resolveQuery(from: url)) {
            case let .post(post): return .post(post, focus: nil)
            case let .comment(comment): return .post(try await client.post(id: comment.postID), focus: comment)
            case let .community(community): return .community(community)
            case let .person(person): return .person(person)
            case let .multiCommunity(multi): return .multi(multi)
            }
        }
    }
}
