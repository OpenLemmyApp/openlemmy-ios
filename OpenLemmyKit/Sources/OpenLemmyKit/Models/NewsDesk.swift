import Foundation

/// The News page's topics, each a handful of well-known, active Lemmy communities.
///
/// Lemmy has no topics of its own, so these lists are chosen by hand. They were picked on
/// 2026-12-21 from the communities with the most followers that had posted in the days
/// before, as seen from lemmy.world. Communities close or move, so the lists need a look
/// now and then (the wiki's maintenance notes say how). A community the user's instance
/// can't reach is skipped and named under the feed, never an error for the whole page.
public enum NewsTopic: String, CaseIterable, Sendable, Codable, Hashable {
    case world, technology, science, business, sports, gaming, entertainment, goodNews
    /// The user's own country, from My Town or the device's region.
    case region

    /// `name@host` of each community, the biggest first.
    public var communities: [String] {
        switch self {
        case .world:
            ["world@lemmy.world", "news@lemmy.world", "worldnews@lemmy.ml", "globalnews@lemmy.zip", "europe@feddit.org"]
        case .technology:
            ["technology@lemmy.world", "technology@lemmy.ml", "hackernews@lemmy.bestiver.se", "technology@lemmy.zip",
             "privacy@lemmy.ml", "cybersecurity@infosec.pub", "android@lemmy.world"]
        case .science:
            ["science@lemmy.world", "space@lemmy.ml", "spaceflight@sh.itjust.works", "climate@slrpnk.net", "health@lemmy.world"]
        case .business:
            ["business@lemmy.world", "economics@lemmy.world", "economics@lemmy.ml"]
        case .sports:
            ["football@sopuli.xyz", "formula1@lemmy.world", "nfl@lemmy.world", "nba@lemmy.world"]
        case .gaming:
            ["games@lemmy.world", "gaming@lemmy.zip", "games@sh.itjust.works", "nintendo@lemmy.world", "pcgaming@lemmy.ca"]
        case .entertainment:
            ["movies@lemmy.world", "television@piefed.social", "music@lemmy.world", "books@lemmy.world", "trailers@lemmy.blahaj.zone"]
        case .goodNews:
            ["upliftingnews@lemmy.world"]
        case .region:
            []
        }
    }

    /// Communities for news from one country (ISO 3166 code, any case). Empty where none
    /// are known; European countries without their own fall back to Europe's.
    public static func regionalCommunities(country code: String?) -> [String] {
        guard let code = code?.uppercased() else { return [] }
        switch code {
        case "TR": return ["turkey@lemmy.world", "Anatolia@lemmy.world", "turkey@lemmy.ml"]
        case "DE": return ["deutschland@feddit.org", "dach@feddit.org", "germany@feddit.org"]
        case "AT", "CH": return ["dach@feddit.org"]
        case "FR": return ["france@jlai.lu"]
        case "IT": return ["news@feddit.it"]
        case "GB": return ["unitedkingdom@feddit.uk"]
        case "US": return ["usa@midwest.social", "usa@lemmy.ml"]
        case "CA": return ["canada@lemmy.ca"]
        case "AU": return ["australia@aussie.zone", "news@aussie.zone"]
        case "NZ": return ["newzealand@lemmy.nz"]
        case "BR": return ["brasil@lemmy.eco.br"]
        case "UA": return ["ukraine@sopuli.xyz"]
        case "FI": return ["suomi@sopuli.xyz"]
        case "JP": return ["japan@lemmy.ml"]
        case "IN": return ["india@lemmy.ml"]
        default:
            return europe.contains(code) ? ["europe@feddit.org"] : []
        }
    }

    private static let europe: Set<String> = [
        "AL", "AD", "BA", "BE", "BG", "BY", "CY", "CZ", "DK", "EE", "ES", "GR", "HR", "HU", "IE", "IS",
        "LI", "LT", "LU", "LV", "MC", "MD", "ME", "MK", "MT", "NL", "NO", "PL", "PT", "RO", "RS", "SE",
        "SI", "SK", "SM", "VA", "XK",
    ]
}

/// How the News feed puts posts from several communities in one order.
public enum NewsOrder: String, CaseIterable, Sendable, Codable, Hashable {
    /// Newest first.
    case latest
    /// Today's best first, by score.
    case topToday

    public var sort: PostSort {
        switch self {
        case .latest: .new
        case .topToday: .top(.day)
        }
    }

    /// True when `a` goes before `b`.
    func precedes(_ a: Post, _ b: Post) -> Bool {
        switch self {
        case .latest: a.published > b.published
        case .topToday: a.score != b.score ? a.score > b.score : a.published > b.published
        }
    }
}

/// One feed made of several communities' feeds.
///
/// Each community's posts come in their own order (newest, or best today). This keeps a
/// few of each and always hands out the one that comes first among them, so the merged
/// feed is in the same order as one community's would be. A community whose page fails
/// (closed, unknown to this instance, its instance down) is left out and listed in
/// `unreachable`; only when every one fails does a page fail.
@MainActor
public final class MergedPostPager {
    public typealias Fetch = @Sendable (_ community: String, _ cursor: String?) async throws -> Page<Post>

    public let communities: [String]
    public let order: NewsOrder
    /// Communities that could not be read, in the order given.
    public private(set) var unreachable: [String] = []

    private let fetch: Fetch
    private let perCommunity: Int
    private var sources: [Source]
    private var handedOut: Set<Int> = []

    private struct Source {
        let name: String
        var buffer: [Post] = []
        var cursor: String?
        var started = false
        var finished = false
        var needsMore: Bool { buffer.isEmpty && !finished }
    }

    /// The marker `nextPage` returns while there is more; any non-nil cursor goes on.
    public static let more = "more"

    public init(communities: [String], order: NewsOrder, perCommunity: Int = 10, fetch: @escaping Fetch) {
        self.communities = communities
        self.order = order
        self.perCommunity = perCommunity
        self.fetch = fetch
        self.sources = communities.map { Source(name: $0) }
    }

    /// The next `size` posts. A nil `cursor` starts over from the top.
    public func nextPage(cursor: String?, size: Int = 20) async throws -> Page<Post> {
        if cursor == nil {
            sources = communities.map { Source(name: $0) }
            unreachable = []
            handedOut = []
        }
        var items: [Post] = []
        var firstError: Error?
        while items.count < size {
            // Top up every community that ran out and may have more, all at once. A
            // community is only compared once its buffer has posts or it has ended, so
            // nothing is handed out before something from another community that comes first.
            let needed = sources.indices.filter { sources[$0].needsMore }
            if !needed.isEmpty {
                let results = await load(needed)
                for (index, result) in results {
                    switch result {
                    case let .success(page):
                        sources[index].started = true
                        // Pinned posts lead a community's page whatever their age, which would
                        // break the order; they are notices about the community, not news.
                        sources[index].buffer = page.items.filter { !$0.isFeaturedInCommunity && !$0.isFeaturedOnInstance }
                        sources[index].cursor = page.nextCursor
                        if page.nextCursor == nil || page.items.isEmpty { sources[index].finished = true }
                    case let .failure(error):
                        sources[index].finished = true
                        if error is CancellationError { throw error }
                        if !sources[index].started { unreachable.append(sources[index].name) }
                        firstError = firstError ?? error
                    }
                }
            }
            guard let next = bestSource() else { break }
            let post = sources[next].buffer.removeFirst()
            // A post can show up twice, crossposted or pinned; hand it out once.
            if handedOut.insert(post.id).inserted { items.append(post) }
        }
        unreachable = communities.filter { unreachable.contains($0) }
        if items.isEmpty, unreachable.count == communities.count, let firstError { throw firstError }
        let more = sources.contains { !$0.buffer.isEmpty || !$0.finished }
        return Page(items: items, nextCursor: more ? Self.more : nil)
    }

    private func bestSource() -> Int? {
        var best: Int?
        for index in sources.indices {
            guard let head = sources[index].buffer.first else { continue }
            if let current = best, let other = sources[current].buffer.first, !order.precedes(head, other) { continue }
            best = index
        }
        return best
    }

    private func load(_ indices: [Int]) async -> [(Int, Result<Page<Post>, Error>)] {
        let fetch = fetch
        let requests = indices.map { (index: $0, name: sources[$0].name, cursor: sources[$0].cursor) }
        return await withTaskGroup(of: (Int, Result<Page<Post>, Error>).self) { group in
            for request in requests {
                group.addTask {
                    do {
                        return (request.index, .success(try await fetch(request.name, request.cursor)))
                    } catch {
                        return (request.index, .failure(error))
                    }
                }
            }
            var results: [(Int, Result<Page<Post>, Error>)] = []
            for await result in group { results.append(result) }
            return results.sorted { $0.0 < $1.0 }
        }
    }
}
