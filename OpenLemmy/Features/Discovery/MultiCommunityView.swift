import SwiftUI
import OpenLemmyKit

/// One multi-community: who made it, which communities it joins, and their posts in one feed.
struct MultiCommunityView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openRoute) private var openRoute
    @State private var multi: MultiCommunity
    @State private var communities: [Community] = []
    @State private var feed: FeedModel
    @State private var showsCommunities = false
    @State private var isChangingFollow = false
    @State private var error: String?

    init(multi: MultiCommunity) {
        _multi = State(initialValue: multi)
        _feed = State(initialValue: FeedModel(listing: .all, multiCommunityID: multi.id))
    }

    private var isSignedIn: Bool { app.activeAccount?.isGuest == false }

    var body: some View {
        PostListView(feed: feed, emptyTitle: "No posts yet", emptyImage: "square.stack.3d.up") {
            VStack(alignment: .leading, spacing: 0) {
                header
                FeedControls(feed: feed)
            }
        }
        .navigationTitle(multi.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if feed.posts.isEmpty { await feed.reload(using: app.client) }
            await loadDetails()
        }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(multi.title).font(.title2.bold())
                    Text(verbatim: multi.fullName).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                if isSignedIn {
                    // Filled to follow, plain once following, as Join and Joined are elsewhere.
                    if multi.subscription == .notSubscribed {
                        followButton.buttonStyle(.accentProminent)
                    } else {
                        followButton.buttonStyle(.bordered).tint(.primary)
                    }
                }
            }
            if let summary = multi.summary {
                Text(summary).font(.subheadline)
            }
            HStack(spacing: 4) {
                if let owner = multi.owner {
                    Button("by \(owner.name)") { openRoute(.person(owner)) }
                        .buttonStyle(.borderless)
                    Text(verbatim: "·")
                }
                Text(multi.subscribers.compactLabel(one: "1 follower") { "\($0) followers" })
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            DisclosureGroup(isExpanded: $showsCommunities) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(communities.filter { !app.hidesAsNSFW($0) }) { community in
                        Button { openRoute(.community(community)) } label: {
                            CommunityRow(community: community)
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } label: {
                Text("\(max(communities.count, multi.communityCount)) communities")
                    .font(.subheadline.weight(.medium))
            }
            .tint(.primary)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private func loadDetails() async {
        guard let client = app.client else { return }
        do {
            let details = try await client.multiCommunity(id: multi.id)
            multi = details.multi
            communities = details.communities
        } catch {
            self.error = error.shownMessage
        }
    }

    private var followButton: some View {
        Button {
            toggleFollow()
        } label: {
            if isChangingFollow {
                ProgressView().controlSize(.small)
            } else {
                Text(multi.subscription == .notSubscribed ? "Follow" : "Following")
            }
        }
        .disabled(isChangingFollow)
    }

    private func toggleFollow() {
        guard app.requireSignIn(), let client = app.client else { return }
        let follow = multi.subscription == .notSubscribed
        isChangingFollow = true
        Task {
            defer { isChangingFollow = false }
            do {
                try await client.follow(multiCommunityID: multi.id, follow)
                multi.subscription = follow ? .subscribed : .notSubscribed
                multi.subscribers += follow ? 1 : -1
            } catch {
                self.error = error.shownMessage
            }
        }
    }
}
