import Foundation
import Testing
@testable import OpenLemmyKit

private func fixture<T: Decodable>(_ name: String, as type: T.Type = T.self) throws -> T {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try LemmyJSON.decoder.decode(T.self, from: Data(contentsOf: url))
}

private func decode<T: Decodable>(_ json: String, as type: T.Type = T.self) throws -> T {
    try LemmyJSON.decoder.decode(T.self, from: Data(json.utf8))
}

@Suite("Lemmy links")
struct LemmyLinkTests {
    private func parse(_ text: String) -> LemmyLink? { URL(string: text).flatMap(LemmyLink.parse) }

    @Test func pagesOfLemmy() {
        #expect(parse("https://lemmy.world/post/123") == .post(host: "lemmy.world", id: 123))
        #expect(parse("https://lemmy.world/comment/45") == .comment(host: "lemmy.world", id: 45))
        #expect(parse("https://lemmy.ml/post/1/comment/2") == .comment(host: "lemmy.ml", id: 2))
        #expect(parse("https://Lemmy.World/c/memes") == .community(name: "memes", host: "lemmy.world"))
        #expect(parse("https://lemmy.world/c/linux@lemmy.ml") == .community(name: "linux", host: "lemmy.ml"))
        #expect(parse("https://lemmy.world/u/someone@beehaw.org") == .person(name: "someone", host: "beehaw.org"))
        #expect(parse("https://voyager.lemmy.ml/m/Horwood") == .multiCommunity(name: "Horwood", host: "voyager.lemmy.ml"))
    }

    @Test func otherLinksStayInTheBrowser() {
        #expect(parse("https://www.reddit.com/u/someone") == nil)
        #expect(parse("https://old.reddit.com/c/x") == nil)
        #expect(parse("https://example.com/post/abc") == nil)
        #expect(parse("https://example.com/posts/12") == nil)
        #expect(parse("https://lemmy.world/c/bad name") == nil)
        #expect(parse("https://lemmy.world/") == nil)
        #expect(parse("mailto:someone@lemmy.world") == nil)
        #expect(parse("https://lemmy.world/post/1/2/3") == nil)
    }

    @Test func resolveQueries() throws {
        let url = try #require(URL(string: "https://lemmy.world/c/linux@lemmy.ml"))
        #expect(LemmyLink.parse(url)?.resolveQuery(from: url) == "https://lemmy.ml/c/linux")
        let post = try #require(URL(string: "https://lemmy.ml/post/9"))
        #expect(LemmyLink.parse(post)?.resolveQuery(from: post) == "https://lemmy.ml/post/9")
    }

    @Test func addressesInSearch() {
        #expect(LemmyLink.lookupAddress(in: " !memes@lemmy.world ") == "https://lemmy.world/c/memes")
        #expect(LemmyLink.lookupAddress(in: "@name@lemmy.ml") == "https://lemmy.ml/u/name")
        #expect(LemmyLink.lookupAddress(in: "https://lemmy.world/u/x") == "https://lemmy.world/u/x")
        #expect(LemmyLink.lookupAddress(in: "https://lemmy.world/c/x@lemmy.ml") == "https://lemmy.ml/c/x")
        #expect(LemmyLink.lookupAddress(in: "@a@b@c.d") == nil)
        #expect(LemmyLink.lookupAddress(in: "!memes@") == nil)
        #expect(LemmyLink.lookupAddress(in: "linux memes") == nil)
        #expect(LemmyLink.lookupAddress(in: "cats") == nil)
        #expect(LemmyLink.lookupAddress(in: "!memes") == nil)
    }
}

@Suite("Discovery decoding")
struct DiscoveryDecodingTests {
    @Test func v3SearchAll() throws {
        let response: V3.FullSearchResponse = try fixture("v3_search")
        #expect(response.posts?.count == 2)
        #expect(response.comments?.count == 2)
        #expect(response.communities?.count == 2)
        #expect(response.users?.count == 2)
        let comment = try #require(response.comments?.first?.model)
        #expect(comment.context != nil, "search comments carry their post")
    }

    @Test func v4SearchAll() throws {
        let response: V4.SearchResponse = try fixture("v4_search")
        #expect(response.comments?.count == 2)
        #expect(response.posts?.count == 2)
        #expect(response.resolve == nil)
        #expect(response.next_page != nil)
    }

    @Test func resolvedCommunity() throws {
        let v3: V3.ResolveResponse = try fixture("v3_resolve")
        guard case let .community(c3)? = v3.object else { Issue.record("v3: \(String(describing: v3.object))"); return }
        #expect(c3.name == "lemmy")
        let v4: V4.ResolvedView = try fixture("v4_resolve")
        guard case let .community(c4)? = v4.object else { Issue.record("v4: \(String(describing: v4.object))"); return }
        #expect(c4.fullName == "lemmy@lemmy.ml")
    }

    @Test func v4ResolvedPerson() throws {
        let view: V4.ResolvedView = try decode("""
        {"type_":"person","person":{"id":3,"name":"dessalines","ap_id":"https://lemmy.ml/u/dessalines","local":false},"is_admin":true,"banned":false}
        """)
        guard case let .person(person)? = view.object else { Issue.record("\(String(describing: view.object))"); return }
        #expect(person.fullName == "dessalines@lemmy.ml")
        #expect(person.isAdmin)
    }

    @Test func v3ModlogMergesEveryList() throws {
        let response: V3.ModlogResponse = try fixture("v3_modlog")
        let (entries, longest) = response.entries
        #expect(entries.count == 29)
        #expect(longest == 2)
        #expect(Set(entries.map(\.id)).count == entries.count, "ids are unique across kinds")
        #expect(zip(entries, entries.dropFirst()).allSatisfy { $0.published >= $1.published })

        let removal = try #require(entries.first { $0.action == .removePost })
        #expect(!removal.isRevert)
        #expect(removal.postTitle != nil)
        #expect(removal.community != nil)
        #expect(removal.reason == "Off topic")
        // A community restored: removed = false.
        #expect(entries.contains { $0.action == .removeCommunity && $0.isRevert })
        // Unbanned from a community: banned = false.
        #expect(entries.contains { $0.action == .banFromCommunity && $0.isRevert })
        // An admin taken off the team: removed = true.
        #expect(entries.contains { $0.action == .addAdmin && $0.isRevert })
        let ban = try #require(entries.first { $0.action == .banFromCommunity && !$0.isRevert })
        #expect(ban.expires != nil)
        #expect(ban.person != nil)
    }

    @Test func v4Modlog() throws {
        let response: V4.Paged<V4.ModlogItem> = try fixture("v4_modlog")
        let entries = response.items.map(\.model)
        #expect(entries.map(\.action) == [.ban, .banFromCommunity, .featurePost, .changeCommunityVisibility, .allowInstance])
        #expect(entries[0].person != nil)
        #expect(entries[2].postTitle != nil)
        #expect(entries[4].instanceDomain != nil)
    }

    @Test func peopleInstancesMultisRandom() throws {
        let people: V4.Paged<V4.PersonDetailsResponse.PersonView> = try fixture("v4_persons")
        #expect(!people.items.isEmpty)
        let instances: V4.Paged<V4.FederatedInstanceView> = try fixture("v4_fed")
        let first = try #require(instances.items.first?.model)
        #expect(first.domain == "piefed.wjs018.xyz")
        #expect(first.software == "piefed")
        let multis: V4.Paged<V4.MultiCommunityView> = try fixture("v4_multi")
        let multi = try #require(multis.items.first?.model)
        #expect(multi.name == "Horwood")
        #expect(multi.communityCount == 2)
        #expect(multi.owner?.name == "mhzawadi")
        let random: V4.CommunityResponse = try fixture("v4_random")
        #expect(!random.community_view.community.name.isEmpty)
    }

    @Test func postTagsAndEmojis() throws {
        let tag: V4.Tag = try decode("""
        {"id":4,"ap_id":"https://x.y/tag/4","name":"news","display_name":"News","community_id":1,"published_at":"2026-01-01T00:00:00Z","deleted":false,"color":"color03"}
        """)
        #expect(tag.model.shownName == "News")
        #expect(tag.model.colorIndex == 3)

        let emojis: V4.CustomEmojisResponse = try decode("""
        {"custom_emojis":[
          {"custom_emoji":{"id":1,"shortcode":"party","image_url":"https://x.y/party.png","alt_text":"party","category":"fun","published_at":"2026-01-01T00:00:00Z"},"keywords":[{"custom_emoji_id":1,"keyword":"yay"}]},
          {"custom_emoji":{"id":2,"shortcode":"bad","image_url":"javascript:alert(1)","alt_text":"","category":"","published_at":"2026-01-01T00:00:00Z"},"keywords":[]}
        ]}
        """)
        let usable = emojis.custom_emojis.compactMap(\.model)
        #expect(usable.count == 1, "only web images")
        #expect(usable[0].keywords == ["yay"])
        #expect(usable[0].markdown == "![party](https://x.y/party.png \"emoji party\")")
    }

    @Test func linkMetadata() throws {
        let response: V3.LinkMetadataResponse = try decode("""
        {"metadata":{"title":"Lemmy","description":" ","image":"https://join-lemmy.org/img.png","content_type":"text/html"}}
        """)
        #expect(response.model.title == "Lemmy")
        #expect(response.model.summary == nil)
        #expect(response.model.imageURL?.host() == "join-lemmy.org")
    }
}

/// Read-only discovery calls on real instances, signed out. Run with `OPENLEMMY_LIVE=1 swift test`.
@Suite("Live discovery", .enabled(if: ProcessInfo.processInfo.environment["OPENLEMMY_LIVE"] == "1"))
struct LiveDiscoveryTests {
    @Test(arguments: ["lemmy.world", "voyager.lemmy.ml"])
    func searchModlogRandomInstances(host: String) async throws {
        let (client, _) = try await LemmyConnector().connect(to: host)

        let all = try await client.search(SearchQuery(term: "linux", limit: 5))
        #expect(!all.posts.isEmpty)
        #expect(!all.comments.isEmpty)
        let comments = try await client.search(SearchQuery(term: "linux", kind: .comments, limit: 5))
        #expect(comments.posts.isEmpty && !comments.comments.isEmpty)
        if let next = comments.nextCursor {
            let more = try await client.search(SearchQuery(term: "linux", kind: .comments, cursor: next, limit: 5))
            #expect(Set(more.comments.map(\.id)).isDisjoint(with: comments.comments.map(\.id)))
        }

        let comment = try #require(comments.comments.first)
        #expect(try await client.comment(id: comment.id).id == comment.id)

        // Search inside one person's posts and comments (the profile's search).
        let theirs = try await client.search(SearchQuery(term: "linux", kind: .comments, creatorID: comment.creator.id, limit: 5))
        #expect(theirs.comments.allSatisfy { $0.creator.id == comment.creator.id })

        let log = try await client.modlog(ModlogQuery(limit: 5))
        #expect(!log.items.isEmpty)
        let removals = try await client.modlog(ModlogQuery(filter: .removedPosts, limit: 5))
        #expect(removals.items.allSatisfy { $0.action == .removePost })

        _ = try await client.randomCommunity(showNSFW: false)

        let linked = try await client.knownInstances(.linked, domain: "lemmy", cursor: nil)
        #expect(!linked.items.isEmpty)
        #expect(linked.items.allSatisfy { $0.domain.contains("lemmy") })

        _ = try await client.customEmojis()
    }

    @Test func v4Directories() async throws {
        let (client, _) = try await LemmyConnector().connect(to: "voyager.lemmy.ml")
        let people = try await client.people(PeopleQuery(listing: .all, limit: 5))
        #expect(!people.items.isEmpty)
        let multis = try await client.multiCommunities(MultiCommunityQuery(limit: 5))
        if let multi = multis.items.first {
            let details = try await client.multiCommunity(id: multi.id)
            #expect(details.multi.id == multi.id)
            _ = try await client.posts(PostQuery(multiCommunityID: multi.id, limit: 5))
        }
        let resolved = try await client.resolve("https://lemmy.ml/c/lemmy")
        guard case .community = resolved else { Issue.record("\(resolved)"); return }
    }

    @Test func v3ResolvesKnownCommunity() async throws {
        let (client, _) = try await LemmyConnector().connect(to: "lemmy.ml")
        let resolved = try await client.resolve("https://lemmy.ml/c/lemmy")
        guard case .community = resolved else { Issue.record("\(resolved)"); return }
    }
}

@Suite("Live address lookup", .enabled(if: ProcessInfo.processInfo.environment["OPENLEMMY_LIVE"] == "1"))
struct LiveAddressTests {
    @Test(arguments: ["lemmy.world", "voyager.lemmy.ml"])
    func searchFindsAddresses(host: String) async throws {
        let (client, _) = try await LemmyConnector().connect(to: host)
        let community = try await client.search(SearchQuery(term: "!lemmy@lemmy.ml", limit: 3))
        guard case let .community(found)? = community.resolved else { Issue.record("\(String(describing: community.resolved))"); return }
        #expect(found.fullName == "lemmy@lemmy.ml")
        let people = try await client.searchPeople("@dessalines@lemmy.ml", limit: 5)
        #expect(people.first?.fullName == "dessalines@lemmy.ml")
    }
}
