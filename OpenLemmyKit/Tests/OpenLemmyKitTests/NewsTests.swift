import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("News and My Town")
struct NewsTests {
    private static func post(_ id: Int, _ community: String, minutesAgo: Double, score: Int = 0) -> Post {
        Post(id: id, title: "p\(id)", published: Date(timeIntervalSince1970: 1_000_000 - minutesAgo * 60),
             creator: Person(id: 1, name: "a"), community: Community(id: 1, name: community, title: community),
             score: score)
    }

    /// Serves each community's posts in pages of `size`, newest first.
    private static func fetcher(_ posts: [String: [Post]], size: Int, failing: Set<String> = []) -> MergedPostPager.Fetch {
        { community, cursor in
            if failing.contains(community) { throw LemmyError.http(status: 404) }
            let all = posts[community] ?? []
            let start = Int(cursor ?? "0") ?? 0
            let end = min(start + size, all.count)
            let items = start < end ? Array(all[start..<end]) : []
            return Page(items: items, nextCursor: end < all.count ? String(end) : nil)
        }
    }

    @MainActor @Test func mergesNewestFirstAcrossPages() async throws {
        let a = (0..<7).map { Self.post(100 + $0, "a", minutesAgo: Double($0 * 10)) }
        let b = (0..<5).map { Self.post(200 + $0, "b", minutesAgo: Double($0 * 10 + 5)) }
        let pager = MergedPostPager(communities: ["a", "b"], order: .latest, fetch: Self.fetcher(["a": a, "b": b], size: 2))
        var seen: [Post] = []
        var cursor: String?
        repeat {
            let page = try await pager.nextPage(cursor: cursor, size: 3)
            seen += page.items
            cursor = page.nextCursor
        } while cursor != nil
        #expect(seen.count == 12)
        #expect(seen.map(\.published) == seen.map(\.published).sorted(by: >))
        #expect(pager.unreachable.isEmpty)
    }

    @MainActor @Test func topTodayGoesByScore() async throws {
        let a = [Self.post(1, "a", minutesAgo: 1, score: 50), Self.post(2, "a", minutesAgo: 2, score: 5)]
        let b = [Self.post(3, "b", minutesAgo: 3, score: 20)]
        let pager = MergedPostPager(communities: ["a", "b"], order: .topToday, fetch: Self.fetcher(["a": a, "b": b], size: 5))
        let page = try await pager.nextPage(cursor: nil)
        #expect(page.items.map(\.id) == [1, 3, 2])
        #expect(page.nextCursor == nil)
    }

    @MainActor @Test func skipsCommunitiesThatFail() async throws {
        let a = [Self.post(1, "a", minutesAgo: 1)]
        let pager = MergedPostPager(communities: ["a", "gone"], order: .latest,
                                    fetch: Self.fetcher(["a": a], size: 5, failing: ["gone"]))
        let page = try await pager.nextPage(cursor: nil)
        #expect(page.items.map(\.id) == [1])
        #expect(pager.unreachable == ["gone"])
        // Starting over clears the list before trying again.
        _ = try await pager.nextPage(cursor: nil)
        #expect(pager.unreachable == ["gone"])
    }

    @MainActor @Test func failsOnlyWhenEveryCommunityFails() async {
        let pager = MergedPostPager(communities: ["x", "y"], order: .latest,
                                    fetch: Self.fetcher([:], size: 5, failing: ["x", "y"]))
        await #expect(throws: LemmyError.self) { try await pager.nextPage(cursor: nil) }
        #expect(pager.unreachable == ["x", "y"])
    }

    @MainActor @Test func handsOutAPostOnce() async throws {
        let shared = Self.post(1, "a", minutesAgo: 1)
        let pager = MergedPostPager(communities: ["a", "b"], order: .latest,
                                    fetch: Self.fetcher(["a": [shared], "b": [shared]], size: 5))
        let page = try await pager.nextPage(cursor: nil)
        #expect(page.items.map(\.id) == [1])
    }

    @MainActor @Test func leavesPinnedPostsOut() async throws {
        var pinned = Self.post(1, "a", minutesAgo: 60 * 24 * 300)
        pinned.isFeaturedInCommunity = true
        let a = [pinned, Self.post(2, "a", minutesAgo: 30)]
        let b = [Self.post(3, "b", minutesAgo: 10)]
        let pager = MergedPostPager(communities: ["a", "b"], order: .latest, fetch: Self.fetcher(["a": a, "b": b], size: 5))
        let page = try await pager.nextPage(cursor: nil)
        #expect(page.items.map(\.id) == [3, 2])
    }

    @Test func topicsAreAddresses() {
        for topic in NewsTopic.allCases where topic != .region {
            #expect(!topic.communities.isEmpty)
            for name in topic.communities {
                let parts = name.split(separator: "@")
                #expect(parts.count == 2 && parts[1].contains("."), "\(name)")
            }
        }
        #expect(NewsTopic.regionalCommunities(country: "tr").first == "turkey@lemmy.world")
        #expect(NewsTopic.regionalCommunities(country: "NL") == ["europe@feddit.org"])
        #expect(NewsTopic.regionalCommunities(country: "ZZ").isEmpty)
        #expect(NewsTopic.regionalCommunities(country: nil).isEmpty)
    }

    // MARK: Open-Meteo

    @Test func decodesWeather() throws {
        let json = """
        {"current":{"temperature_2m":12.4,"apparent_temperature":10.1,"weather_code":61,"is_day":0,
        "wind_speed_10m":14.2,"relative_humidity_2m":81},
        "daily":{"time":["2026-12-21","2026-12-22"],"weather_code":[61,null],
        "temperature_2m_max":[13.0,11.0],"temperature_2m_min":[7.5,6.0]}}
        """
        let weather = try OpenMeteo.decodeWeather(Data(json.utf8))
        #expect(weather.temperature == 12.4)
        #expect(weather.condition == .rain)
        #expect(!weather.isDay)
        #expect(weather.days.count == 1, "a day with a missing value is left out")
        #expect(weather.days.first?.date.day == 21)
        #expect(throws: OpenMeteo.Failure.unexpectedAnswer) { try OpenMeteo.decodeWeather(Data("{}".utf8)) }
    }

    @Test func conditions() {
        #expect(WeatherCondition(code: 0) == .clear)
        #expect(WeatherCondition(code: 95) == .thunderstorm)
        #expect(WeatherCondition(code: 1234) == .unknown)
        #expect(WeatherCondition.clear.symbol(isDay: false) == "moon.stars.fill")
    }

    @Test func sendsLittle() async throws {
        let log = RequestLog()
        let session = StubProtocol.session { request in
            log.add(request)
            if request.url?.host() == "geocoding-api.open-meteo.com" {
                return (200, """
                {"results":[{"id":745044,"name":"İstanbul","latitude":41.01384,"longitude":28.94966,
                "timezone":"Europe/Istanbul","country":"Türkiye","country_code":"TR","admin1":"İstanbul"},
                {"id":1,"name":"Nowhere","latitude":1,"longitude":1,"timezone":"Not/AZone"}]}
                """)
            }
            return (200, #"{"current":{"temperature_2m":5,"weather_code":0}}"#)
        }
        let meteo = OpenMeteo(session: session)
        let towns = try await meteo.searchTowns("  istanbul ", language: "tr-TR")
        #expect(towns.map(\.name) == ["İstanbul"], "a town without a real time zone is dropped")
        let town = try #require(towns.first)
        #expect(town.countryCode == "TR")
        _ = try await meteo.weather(in: town)

        let requests = log.requests
        #expect(requests.count == 2)
        let searchURL = try #require(requests[0].url)
        let search = try #require(URLComponents(url: searchURL, resolvingAgainstBaseURL: false))
        #expect(search.queryItems?.first { $0.name == "name" }?.value == "istanbul")
        #expect(search.queryItems?.first { $0.name == "language" }?.value == "tr")
        let forecastURL = try #require(requests[1].url)
        let forecast = try #require(URLComponents(url: forecastURL, resolvingAgainstBaseURL: false))
        #expect(forecast.host == "api.open-meteo.com")
        #expect(forecast.queryItems?.first { $0.name == "latitude" }?.value == "41.01")
        #expect(forecast.queryItems?.first { $0.name == "longitude" }?.value == "28.95")
        for request in requests {
            #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        }
        // Too short to search: nothing is sent.
        #expect(try await meteo.searchTowns("i", language: "tr").isEmpty)
        #expect(log.requests.count == 2)
    }
}
