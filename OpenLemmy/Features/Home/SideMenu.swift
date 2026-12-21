import SwiftUI
import OpenLemmyKit

/// The menu that slides in from the left: feeds and your communities.
struct SideMenu: View {
    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @State private var isPickingRandom = false
    @State private var randomError: String?
    @State private var isCreatingCommunity = false

    private var isSignedIn: Bool { app.activeAccount?.isGuest == false }

    private var listings: [ListingType] {
        isSignedIn ? ListingType.allCases : [.local, .all]
    }

    private func sorted(_ communities: [Community]) -> [Community] {
        communities.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    accountHeader
                    menuRow {
                        home.open(.myLemming)
                    } label: {
                        Label {
                            Text("My Lemming")
                        } icon: {
                            // The Lemmy logo, drawn in lines like the symbols beside it.
                            Image("LemmyMark")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 26, height: 26)
                        }
                        Spacer()
                    }
                }

                section("Feeds") {
                    ForEach(listings, id: \.self) { listing in
                        menuRow {
                            home.showFeed(listing, using: app.client)
                        } label: {
                            Label(listing.title, systemImage: listing.systemImage)
                            Spacer()
                            if home.feed.listing == listing && home.path.isEmpty {
                                Image(systemName: "checkmark").foregroundStyle(.tint)
                            }
                        }
                    }
                }

                if app.isAdmin {
                    section("Your instance") {
                        menuRow {
                            home.open(.applications)
                        } label: {
                            Label("Applications", systemImage: "person.crop.circle.badge.questionmark")
                            Spacer()
                            badge(app.moderationCounts.applications, .orange)
                        }
                        menuRow {
                            home.open(.admin)
                        } label: {
                            Label("Admin tools", systemImage: "server.rack")
                            Spacer()
                        }
                    }
                }

                if let me = app.me, app.isModerator {
                    section("Moderating") {
                        menuRow {
                            home.open(.reports(nil))
                        } label: {
                            Label("Reports", systemImage: "flag")
                            Spacer()
                            badge(app.reportCount, .red)
                        }
                        if app.moderationCounts.pendingFollowers > 0 {
                            menuRow {
                                home.open(.joinRequests)
                            } label: {
                                Label("Join requests", systemImage: "person.badge.clock")
                                Spacer()
                                badge(app.moderationCounts.pendingFollowers, .orange)
                            }
                        }
                        ForEach(sorted(me.moderates)) { communityRow($0) }
                    }
                }

                section("Daily") {
                    menuRow {
                        home.open(.news(nil))
                    } label: {
                        Label("News", systemImage: "newspaper")
                        Spacer()
                    }
                    menuRow {
                        home.open(.myTown)
                    } label: {
                        Label("My Town", systemImage: "building.2")
                        Spacer()
                    }
                }

                section("Discover") {
                    menuRow {
                        home.open(.exploreCommunities)
                    } label: {
                        Label("Explore communities", systemImage: "safari")
                        Spacer()
                    }
                    menuRow {
                        openRandomCommunity()
                    } label: {
                        Label("Random community", systemImage: "dice")
                        Spacer()
                        if isPickingRandom { ProgressView().controlSize(.small) }
                    }
                    .disabled(isPickingRandom)
                    if app.client?.hasMultiCommunities == true {
                        menuRow {
                            home.open(.multiCommunities)
                        } label: {
                            Label("Multi-communities", systemImage: "square.stack.3d.up")
                            Spacer()
                        }
                    }
                    if app.client?.hasPeopleDirectory == true {
                        menuRow {
                            home.open(.people)
                        } label: {
                            Label("People", systemImage: "person.2")
                            Spacer()
                        }
                    }
                    menuRow {
                        home.open(.instances)
                    } label: {
                        Label("Instances", systemImage: "server.rack")
                        Spacer()
                    }
                    menuRow {
                        home.open(.modlog(nil))
                    } label: {
                        Label("Moderation log", systemImage: "list.bullet.rectangle")
                        Spacer()
                    }
                }

                section("Your communities") {
                    if isSignedIn {
                        menuRow {
                            isCreatingCommunity = true
                        } label: {
                            Label("New community", systemImage: "plus")
                            Spacer()
                        }
                    }
                    if let me = app.me, !me.follows.isEmpty {
                        ForEach(sorted(me.follows)) { communityRow($0) }
                    } else if isSignedIn {
                        Text("Communities you join show up here.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 20)
                    } else {
                        Text("Sign in to see the communities you follow.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 20)
                    }
                }
            }
            .padding(.vertical, 16)
        }
        .scrollIndicators(.hidden)
        .task(id: app.sessionID) { await app.refreshReportCount() }
        .sheet(isPresented: $isCreatingCommunity) {
            CommunityEditor { community in
                guard let community else { return }
                home.open(.community(community))
                // Lemmy makes you its moderator and member.
                Task { await app.refreshSession() }
            }
        }
        .alert("Couldn't pick a community", isPresented: Binding(get: { randomError != nil }, set: { if !$0 { randomError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(randomError ?? "")
        }
    }

    private func openRandomCommunity() {
        guard let client = app.client else { return }
        isPickingRandom = true
        Task {
            defer { isPickingRandom = false }
            do {
                // NSFW only for accounts that show it.
                let community = try await client.randomCommunity(showNSFW: app.me?.showNSFW == true)
                home.open(.community(community))
            } catch {
                randomError = error.shownMessage
            }
        }
    }

    private var accountHeader: some View {
        Button {
            home.selectedTab = .you
            home.isMenuOpen = false
        } label: {
            HStack(spacing: 12) {
                AvatarView(
                    url: app.activeAccount?.avatarURL,
                    name: app.activeAccount?.username ?? app.activeAccount?.host ?? "?",
                    size: 44
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.activeAccount?.username ?? String(localized: "Guest"))
                        .font(.headline)
                    Text(app.activeAccount?.host ?? "")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func section<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .padding(.horizontal, 20)
                .padding(.bottom, 4)
            content()
        }
    }

    @ViewBuilder
    private func badge(_ count: Int, _ color: Color) -> some View {
        if count > 0 {
            Text(count.compact)
                .font(.caption.bold())
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .foregroundStyle(.white)
                .background(color, in: Capsule())
                .accessibilityLabel("\(count) waiting")
        }
    }

    private func communityRow(_ community: Community) -> some View {
        menuRow {
            home.open(.community(community))
        } label: {
            AvatarView(url: community.iconURL, name: community.name, size: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text(community.title).lineLimit(1)
                if let host = community.host, host != app.activeAccount?.host {
                    Text(host).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
        }
    }

    private func menuRow<Label: View>(action: @escaping () -> Void, @ViewBuilder label: () -> Label) -> some View {
        Button(action: action) {
            HStack(spacing: 12) { label() }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
