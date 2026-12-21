import SwiftUI
import OpenLemmyKit

/// News by topic: a few well-known communities per topic, their posts in one feed.
struct NewsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openRoute) private var openRoute
    @AppStorage("news.topic") private var savedTopic: NewsTopic = .world
    @AppStorage("news.order") private var order: NewsOrder = .latest
    @AppStorage(TownPrefs.key) private var townData = Data()
    @State private var topic: NewsTopic
    @State private var feed = FeedModel(loader: { _, _ in Page(items: [], nextCursor: nil) })
    @State private var pager: MergedPostPager?
    @State private var unreachable: [String] = []
    @State private var showsSources = false

    init(startingTopic: NewsTopic? = nil) {
        let saved = UserDefaults.standard.string(forKey: "news.topic").flatMap(NewsTopic.init(rawValue:))
        _topic = State(initialValue: startingTopic ?? saved ?? .world)
    }

    /// My Town's country, or else the device's region.
    private var countryCode: String? {
        TownPrefs.decode(townData)?.countryCode ?? Locale.current.region?.identifier
    }

    private var communities: [String] {
        topic == .region ? NewsTopic.regionalCommunities(country: countryCode) : topic.communities
    }

    var body: some View {
        PostListView(feed: feed, emptyTitle: "No news yet", emptyImage: "newspaper") {
            VStack(alignment: .leading, spacing: 0) {
                topicPicker
                orderPicker
                if communities.isEmpty {
                    noRegionalNews
                } else {
                    sources
                }
            }
        }
        .navigationTitle("News")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: FeedKey(topic: topic, order: order, session: app.sessionID, network: app.networkID, country: countryCode)) {
            await rebuild()
        }
        .onChange(of: feed.isLoading) { _, loading in
            if !loading { unreachable = pager?.unreachable ?? [] }
        }
    }

    private struct FeedKey: Hashable {
        let topic: NewsTopic
        let order: NewsOrder
        let session: String
        let network: Int
        let country: String?
    }

    /// A new feed for the topic and order picked, read through the active account's instance.
    private func rebuild() async {
        guard let client = app.client else { return }
        guard !communities.isEmpty else {
            // Nothing to read: the header says so, with no "no posts" under it.
            pager = nil
            feed = FeedModel(loader: { _, _ in Page(items: [], nextCursor: nil) })
            return
        }
        let pager = MergedPostPager(communities: communities, order: order) { name, cursor in
            try await client.posts(PostQuery(listing: .all, sort: order.sort, community: .name(name), cursor: cursor, limit: 10))
        }
        self.pager = pager
        unreachable = []
        // Filtered like the front page: these are communities the app picked, not the user.
        feed = FeedModel(loader: { _, cursor in try await pager.nextPage(cursor: cursor) }, filteredAs: .frontPage)
        await feed.reload(using: client)
    }

    private var topicPicker: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Self.topics, id: \.self) { item in
                    Button {
                        topic = item
                        savedTopic = item
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: item.systemImage)
                            Text(item.title(country: countryCode))
                        }
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .foregroundStyle(topic == item ? Color(.systemBackground) : .primary)
                            .background(topic == item ? Color.primary : Color(.secondarySystemBackground), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(topic == item ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
    }

    private var orderPicker: some View {
        HStack {
            Menu {
                Picker("Order", selection: $order) {
                    ForEach(NewsOrder.allCases, id: \.self) { item in
                        Label(item.title, systemImage: item.systemImage).tag(item)
                    }
                }
            } label: {
                MenuChip(title: order.title, systemImage: order.systemImage)
            }
            Spacer()
        }
        .buttonStyle(.borderless)
        .tint(.primary)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    /// Which communities the feed comes from, and the ones this instance couldn't reach.
    private var sources: some View {
        DisclosureGroup(isExpanded: $showsSources) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(communities, id: \.self) { name in
                    Button {
                        if let url = Self.link(to: name) { openRoute(.link(url)) }
                    } label: {
                        HStack {
                            Text(verbatim: "!\(name)").foregroundStyle(.primary)
                            Spacer()
                            if unreachable.contains(name) {
                                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                                    .accessibilityLabel("Not reachable")
                            }
                        }
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if !unreachable.isEmpty {
                    Text("Communities marked \(Image(systemName: "exclamationmark.triangle")) couldn't be read through \(app.activeAccount?.host ?? ""). It may not know them yet, or not connect to their instance.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                }
            }
            .font(.subheadline)
        } label: {
            Text("From \(communities.count) communities")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .tint(.secondary)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var noRegionalNews: some View {
        ContentUnavailableView {
            Label("No news communities known here", systemImage: "map")
        } description: {
            Text("OpenLemmy doesn't know news communities for your country yet. Pick your town in My Town, or look for communities and start one.")
        } actions: {
            Button("My Town") { openRoute(.myTown) }
                .buttonStyle(.accentProminent)
            Button("Explore communities") { openRoute(.exploreCommunities) }
        }
    }

    /// Your country right after World.
    static let topics: [NewsTopic] = [.world, .region] + NewsTopic.allCases.filter { $0 != .world && $0 != .region }

    static func link(to community: String) -> URL? {
        let parts = community.split(separator: "@")
        guard parts.count == 2 else { return nil }
        return URL(string: "https://\(parts[1])/c/\(parts[0])")
    }
}

extension NewsTopic {
    func title(country: String?) -> String {
        switch self {
        case .world: String(localized: "World")
        case .technology: String(localized: "Technology")
        case .science: String(localized: "Science")
        case .business: String(localized: "Business")
        case .sports: String(localized: "Sports")
        case .gaming: String(localized: "Gaming")
        case .entertainment: String(localized: "Entertainment")
        case .goodNews: String(localized: "Good news")
        case .region:
            country.flatMap { Locale.current.localizedString(forRegionCode: $0) } ?? String(localized: "My country")
        }
    }

    var systemImage: String {
        switch self {
        case .world: "globe"
        case .technology: "cpu"
        case .science: "atom"
        case .business: "chart.line.uptrend.xyaxis"
        case .sports: "sportscourt"
        case .gaming: "gamecontroller"
        case .entertainment: "film"
        case .goodNews: "sun.max"
        case .region: "mappin.and.ellipse"
        }
    }
}

extension NewsOrder {
    var title: String {
        switch self {
        case .latest: String(localized: "Latest")
        case .topToday: String(localized: "Top today")
        }
    }

    var systemImage: String {
        switch self {
        case .latest: "clock"
        case .topToday: "chart.bar"
        }
    }
}
