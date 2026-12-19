import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Connector")
struct ConnectorTests {
    @Test(arguments: [
        ("lemmy.world", "lemmy.world"),
        ("  Lemmy.World ", "lemmy.world"),
        ("https://lemmy.world/c/memes", "lemmy.world"),
        ("http://programming.dev/", "programming.dev"),
        ("someone@sh.itjust.works", "sh.itjust.works"),
    ])
    func normalizesHosts(input: String, expected: String) throws {
        #expect(try LemmyConnector.normalizeHost(input) == expected)
    }

    @Test(arguments: ["", "localhost", "not a host", "https://"])
    func rejectsBadHosts(input: String) {
        #expect(throws: LemmyError.self) { try LemmyConnector.normalizeHost(input) }
    }

    @Test(arguments: [
        ("0.19.22", APIVersion.v3),
        ("0.19.22-8-g1bb0e7e6c", .v3),
        ("1.0.0-nightly-2026-12-13", .v4),
        ("1.2.0", .v4),
        ("v1.0.0", .v4),
        ("garbage", .v3),
    ])
    func picksAPIVersion(version: String, expected: APIVersion) {
        #expect(LemmyConnector.apiVersion(forServerVersion: version) == expected)
    }
}

@Suite("Models")
struct ModelTests {
    private func makePost(vote: Vote = .none, score: Int = 10) -> Post {
        Post(
            id: 1, title: "t", published: .now,
            creator: Person(id: 1, name: "a"),
            community: Community(id: 1, name: "c", title: "C"),
            score: score, upvotes: 12, downvotes: 2, myVote: vote
        )
    }

    @Test func votingUpdatesCounts() {
        let up = makePost().applyingVote(.up)
        #expect(up.score == 11 && up.upvotes == 13 && up.myVote == .up)

        let flipped = up.applyingVote(.down)
        #expect(flipped.score == 9 && flipped.upvotes == 12 && flipped.downvotes == 3)

        let cleared = flipped.applyingVote(.none)
        #expect(cleared.score == 10 && cleared.downvotes == 2 && cleared.myVote == .none)
    }

    @Test func toggling() {
        #expect(Vote.up.toggled(.up) == .none)
        #expect(Vote.none.toggled(.up) == .up)
        #expect(Vote.up.toggled(.down) == .down)
    }

    @Test func commentPaths() {
        #expect(Comment.parsePath("0.12.57") == [12, 57])
        #expect(Comment.parsePath("0.5") == [5])
    }

    @Test func mediaDetection() {
        var post = makePost()
        post.url = URL(string: "https://x.org/a.PNG")
        #expect(post.media == .image(URL(string: "https://x.org/a.PNG")!))
        post.url = URL(string: "https://x.org/clip.mp4")
        #expect(post.media == .video(URL(string: "https://x.org/clip.mp4")!))
        post.url = URL(string: "https://news.example/story")
        #expect(post.media == .link(URL(string: "https://news.example/story")!, thumbnail: nil))
    }

    @Test func imgurGifvPlaysAsItsMP4() {
        var post = makePost()
        post.url = URL(string: "https://i.imgur.com/AbC123x.gifv")
        post.urlContentType = "text/html"
        #expect(post.media == .video(URL(string: "https://i.imgur.com/AbC123x.mp4")!))
        post.url = URL(string: "https://imgur.com/AbC123x.gifv")
        #expect(post.media == .video(URL(string: "https://i.imgur.com/AbC123x.mp4")!))
        // Not imgur, not https, or an odd name: left as it is.
        for link in ["https://evil.example/AbC123x.gifv", "http://i.imgur.com/AbC123x.gifv",
                     "https://i.imgur.com/a%2F..%2Fb.gifv", "https://i.imgur.com.evil.example/x.gifv"] {
            post.url = URL(string: link)
            #expect(PostMedia.knownHostVideo(post.url!) == nil, "\(link)")
        }
    }

    @Test func dates() {
        #expect(LemmyJSON.parseDate("2026-12-13T08:47:51.084027Z") != nil)
        #expect(LemmyJSON.parseDate("2026-12-13T08:47:51Z") != nil)
        #expect(LemmyJSON.parseDate("2026-12-13T08:47:51.084027") != nil)
        #expect(LemmyJSON.parseDate("yesterday") == nil)
    }
}

@Suite("Accounts")
struct AccountTests {
    @Test func upsertReplacesSameUserAndActivates() {
        var list = AccountList()
        list.upsert(Account(host: "lemmy.world", apiVersion: .v3))
        list.upsert(Account(host: "lemmy.world", username: "Arif", apiVersion: .v3))
        list.upsert(Account(host: "lemmy.world", username: "arif", displayName: "New", apiVersion: .v3))
        #expect(list.accounts.count == 2)
        #expect(list.active?.displayName == "New")

        list.remove(id: "arif@lemmy.world")
        #expect(list.active?.isGuest == true)
    }

    @Test func persistsThroughDefaults() throws {
        let defaults = try #require(UserDefaults(suiteName: "openlemmy.tests.\(UUID())"))
        var list = AccountList()
        list.upsert(Account(host: "programming.dev", username: "a", apiVersion: .v4))
        list.save(to: defaults)
        #expect(AccountList.load(from: defaults) == list)
    }

    @Test func tokenStore() throws {
        let store = InMemoryTokenStore()
        try store.setToken("abc", for: "a@b.c")
        #expect(store.token(for: "a@b.c") == "abc")
        try store.setToken(nil, for: "a@b.c")
        #expect(store.token(for: "a@b.c") == nil)
    }
}

@Suite("Security")
struct SecurityTests {
    @Test(arguments: [
        ("https://lemmy.world/api/v3/site", "https://lemmy.world/api/v3/site/", true),
        ("https://lemmy.world/api/v3/site", "https://LEMMY.world/other", true),
        ("https://lemmy.world/api/v3/site", "http://lemmy.world/api/v3/site", false),
        ("https://lemmy.world/api/v3/site", "https://evil.example/collect", false),
        ("https://lemmy.world/api/v3/site", "https://lemmy.world.evil.example/", false),
        ("https://lemmy.world/api/v3/site", "https://lemmy.world:8443/", false),
    ])
    func redirects(from: String, to: String, allowed: Bool) {
        #expect(RedirectGuard.allows(from: URL(string: from), to: URL(string: to)) == allowed)
    }

    @Test func storedAccountsWithBadHostsAreDropped() throws {
        let defaults = try #require(UserDefaults(suiteName: "openlemmy.tests.\(UUID())"))
        var list = AccountList()
        list.upsert(Account(host: "lemmy.world", username: "a", apiVersion: .v3))
        list.upsert(Account(host: "evil.example/path?x=", username: "b", apiVersion: .v3))
        list.save(to: defaults)

        let loaded = AccountList.load(from: defaults)
        #expect(loaded.accounts.map(\.host) == ["lemmy.world"])
        #expect(loaded.active?.host == "lemmy.world")
    }
}
