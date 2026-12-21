import SwiftUI
import OpenLemmyKit

/// Every community the instance knows about, busiest first, to find new ones to join.
struct ExploreCommunitiesView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openRoute) private var openRoute
    @State private var model = ExploreCommunitiesModel()
    @State private var error: String?
    /// NSFW communities stay out of the list unless asked for, even when the account
    /// shows NSFW posts: browsing should not open on adult communities by surprise.
    @AppStorage("explore.showNSFW") private var showNSFW = false

    private var accountShowsNSFW: Bool { app.me?.showNSFW == true }

    var body: some View {
        List {
            controls
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)

            ForEach(model.items) { item in
                Button {
                    openRoute(.community(item.community))
                } label: {
                    ExploreCommunityRow(
                        item: item,
                        isChanging: model.changing.contains(item.id),
                        onFollow: { toggleFollow(item) }
                    )
                }
                .buttonStyle(.plain)
                .onAppear { if item.id == model.items.last?.id { Task { await model.loadMore(using: app.client) } } }
            }

            footer
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .navigationTitle("Explore communities")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.reload(using: app.client) }
        .task(id: query) { [query] in
            model.query = query
            await model.reload(using: app.client)
        }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private var query: CommunityListQuery {
        CommunityListQuery(
            listing: model.listing, sort: model.sort,
            showNSFW: accountShowsNSFW && showNSFW
        )
    }

    // MARK: Controls

    private var controls: some View {
        HStack(spacing: 8) {
            Menu {
                Picker("Communities", selection: $model.listing) {
                    Label("All instances", systemImage: "globe").tag(ListingType.all)
                    Label(app.activeAccount?.host ?? String(localized: "This instance"), systemImage: "house")
                        .tag(ListingType.local)
                }
            } label: {
                MenuChip(
                    title: model.listing == .local
                        ? (app.activeAccount?.host ?? String(localized: "This instance"))
                        : String(localized: "All instances"),
                    systemImage: model.listing == .local ? "house" : "globe"
                )
            }

            Menu {
                Picker("Sort", selection: $model.sort) {
                    ForEach(CommunitySort.allCases, id: \.self) { sort in
                        Label(sort.title, systemImage: sort.systemImage).tag(sort)
                    }
                }
                if accountShowsNSFW {
                    Divider()
                    Toggle("Show NSFW communities", isOn: $showNSFW)
                }
            } label: {
                MenuChip(title: model.sort.title, systemImage: model.sort.systemImage)
            }
            Spacer()
        }
        .buttonStyle(.borderless)
        .tint(.primary)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var footer: some View {
        if let failure = model.error {
            VStack(spacing: 8) {
                Text(failure).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Try again") { Task { await model.loadMore(using: app.client) } }
                    .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        } else if model.isLoading {
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 16)
        } else if model.items.isEmpty {
            ContentUnavailableView("No communities", systemImage: "person.3",
                                   description: Text("Nothing to show with these filters."))
        }
    }

    // MARK: Actions

    private func toggleFollow(_ item: CommunityListItem) {
        guard app.requireSignIn() else { return }
        Task {
            do {
                try await model.setFollow(item.subscription == .notSubscribed, for: item, app: app)
            } catch {
                self.error = error.shownMessage
            }
        }
    }
}

// MARK: - Model

@MainActor
@Observable
final class ExploreCommunitiesModel {
    var listing: ListingType = .all
    var sort: CommunitySort = .active
    var query = CommunityListQuery()

    private(set) var items: [CommunityListItem] = []
    private(set) var isLoading = false
    private(set) var error: String?
    private(set) var changing: Set<Int> = []
    private var nextCursor: String?
    private var isFinished = false
    /// Bumped on every reload so a slow page from an older query is dropped.
    private var generation = 0

    func reload(using client: (any LemmyClient)?) async {
        generation += 1
        items = []
        nextCursor = nil
        isFinished = false
        error = nil
        isLoading = false
        await loadMore(using: client)
    }

    func loadMore(using client: (any LemmyClient)?) async {
        guard let client, !isLoading, !isFinished else { return }
        let started = generation
        isLoading = true
        error = nil
        var request = query
        request.cursor = nextCursor
        do {
            let page = try await client.communities(request)
            guard started == generation else { return }
            let known = Set(items.map(\.id))
            items += page.items.filter { !known.contains($0.id) }
            nextCursor = page.nextCursor
            isFinished = page.nextCursor == nil
        } catch is CancellationError {
        } catch {
            if started == generation { self.error = error.localizedDescription }
        }
        if started == generation { isLoading = false }
    }

    func setFollow(_ follow: Bool, for item: CommunityListItem, app: AppModel) async throws {
        changing.insert(item.id)
        defer { changing.remove(item.id) }
        try await app.follow(item.community, follow)
        // Another instance may keep the request pending, so ask rather than guess.
        let state: SubscriptionState
        if let client = app.client, let fresh = try? await client.community(id: item.id) {
            state = fresh.subscription
        } else {
            state = follow ? .subscribed : .notSubscribed
        }
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index].subscription = state
        }
    }
}

// MARK: - Row

private struct ExploreCommunityRow: View {
    let item: CommunityListItem
    let isChanging: Bool
    let onFollow: () -> Void

    private var community: Community { item.community }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarView(url: community.iconURL, name: community.name, size: 44)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(community.title).font(.body.weight(.semibold)).lineLimit(1)
                    if community.isNSFW {
                        Text("NSFW").font(.caption2.bold()).foregroundStyle(.red)
                    }
                }
                Text(verbatim: "!\(community.fullName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                stats
                if let summary = community.summary?.markdownPreview, !summary.isEmpty {
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            followButton
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private var stats: some View {
        HStack(spacing: 4) {
            if let subscribers = community.subscribers {
                Text(subscribers.compactLabel(one: "1 member") { "\($0) members" })
            }
            if let active = item.activeMonth {
                Text(verbatim: "·")
                Text("\(active.compact) active this month")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    @ViewBuilder
    private var followButton: some View {
        Group {
            if isChanging {
                ProgressView().frame(width: 72, height: 30)
            } else {
                switch item.subscription {
                case .notSubscribed:
                    Button("Join", action: onFollow)
                        .buttonStyle(.accentProminent)
                case .subscribed:
                    Button("Joined", action: onFollow)
                        .buttonStyle(.bordered)
                        .tint(.primary)
                        .accessibilityHint("Leaves the community")
                case .pending:
                    Button("Pending", action: onFollow)
                        .buttonStyle(.bordered)
                        .tint(.secondary)
                        .accessibilityHint("Cancels the join request")
                }
            }
        }
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .fontWeight(.semibold)
    }
}

extension CommunitySort {
    var title: String {
        switch self {
        case .active: String(localized: "Most active")
        case .members: String(localized: "Most members")
        case .new: String(localized: "New")
        }
    }

    var systemImage: String {
        switch self {
        case .active: "flame"
        case .members: "person.3"
        case .new: "sparkles"
        }
    }
}
