import SwiftUI
import OpenLemmyKit

/// A single community's posts.
///
/// A first version: the full community page (banner with Liquid Glass buttons, search in
/// the community, share, moderator contact) comes with the communities milestone.
struct CommunityFeedView: View {
    let community: Community

    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @State private var feed: FeedModel
    @State private var isComposing = false

    init(community: Community) {
        self.community = community
        _feed = State(initialValue: FeedModel(listing: .all, community: .id(community.id)))
    }

    var body: some View {
        PostListView(feed: feed) {
            VStack(alignment: .leading, spacing: 0) {
                header
                FeedControls(feed: feed)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if app.requireSignIn() { isComposing = true }
                } label: {
                    Label("New post", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $isComposing) {
            // The new post shows up at the top once the feed is sorted by New; reload either way.
            PostComposer(community: community) { _ in Task { await feed.reload(using: app.client) } }
        }
        .task { if feed.posts.isEmpty { await feed.reload(using: app.client) } }
        .onChange(of: home.updatedPost) { _, post in if let post { feed.replace(post) } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let banner = community.bannerURL {
                AsyncImage(url: banner) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Color(.secondarySystemBackground)
                    }
                }
                .frame(height: 110)
                .frame(maxWidth: .infinity)
                .clipped()
            }
            HStack(spacing: 12) {
                AvatarView(url: community.iconURL, name: community.name, size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(community.title).font(.title3.bold()).lineLimit(2)
                    Text(community.fullName).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    if let subscribers = community.subscribers {
                        Text("\(subscribers.compact) members").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 16)
            if let summary = community.summary {
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .padding(.horizontal, 16)
            }
        }
        .padding(.bottom, 4)
    }
}
