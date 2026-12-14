import Foundation
import Testing
@testable import OpenLemmyKit

/// Hits real instances, read-only and signed out. Run with `OPENLEMMY_LIVE=1 swift test`.
@Suite("Live instances", .enabled(if: ProcessInfo.processInfo.environment["OPENLEMMY_LIVE"] == "1"))
struct LiveTests {
    @Test(arguments: [("lemmy.world", APIVersion.v3), ("voyager.lemmy.ml", .v4)])
    func readFrontPageAndComments(host: String, expected: APIVersion) async throws {
        let (client, info) = try await LemmyConnector().connect(to: host)
        #expect(client.apiVersion == expected)
        #expect(!info.name.isEmpty)

        let page = try await client.posts(PostQuery(listing: .all, sort: .top(.week), limit: 5))
        #expect(!page.items.isEmpty)
        #expect(page.nextCursor != nil)

        let next = try await client.posts(PostQuery(listing: .all, sort: .top(.week), cursor: page.nextCursor, limit: 5))
        #expect(Set(next.items.map(\.id)).isDisjoint(with: page.items.map(\.id)))

        let busiest = try #require(page.items.max { $0.commentCount < $1.commentCount })
        let single = try await client.post(id: busiest.id)
        #expect(single.id == busiest.id)

        let comments = try await client.comments(CommentQuery(postID: busiest.id, limit: 20))
        if busiest.commentCount > 0 { #expect(!comments.isEmpty) }
        #expect(!CommentTree.build(comments).isEmpty || comments.isEmpty)

        await #expect(throws: LemmyError.self) {
            _ = try await client.vote(postID: busiest.id, .up)
        }
    }

    @Test(arguments: ["lemmy.world", "voyager.lemmy.ml"])
    func communityPage(host: String) async throws {
        let (client, _) = try await LemmyConnector().connect(to: host)
        let community = try #require(try await client.searchCommunities("linux", limit: 1).first)
        let details = try await client.community(id: community.id)
        #expect(details.community.id == community.id)
        #expect(details.stats.subscribers > 0)
        #expect(!details.moderators.isEmpty)
        #expect(details.created != nil)
        let found = try await client.searchPosts("linux", communityID: community.id, limit: 5)
        #expect(found.allSatisfy { $0.community.id == community.id })
    }

    @Test(arguments: ["lemmy.world", "voyager.lemmy.ml"])
    func communityDirectory(host: String) async throws {
        let (client, _) = try await LemmyConnector().connect(to: host)
        for sort in CommunitySort.allCases {
            let first = try await client.communities(CommunityListQuery(sort: sort, limit: 5))
            #expect(!first.items.isEmpty, "\(sort)")
            #expect(first.items.allSatisfy { !$0.community.isNSFW })
            let cursor = try #require(first.nextCursor, "\(sort)")
            let second = try await client.communities(CommunityListQuery(sort: sort, cursor: cursor, limit: 5))
            #expect(Set(first.items.map(\.id)).isDisjoint(with: second.items.map(\.id)), "\(sort)")
        }
    }

    @Test(arguments: ["lemmy.world", "voyager.lemmy.ml"])
    func communitySearch(host: String) async throws {
        let (client, _) = try await LemmyConnector().connect(to: host)
        let found = try await client.searchCommunities("linux", limit: 5)
        #expect(!found.isEmpty)
        #expect(found.allSatisfy { !$0.name.isEmpty && $0.actorID != nil })

        let posts = try await client.searchPosts("linux", limit: 5)
        #expect(!posts.isEmpty)

        let byAddress = try await client.searchCommunities("linux@lemmy.ml", limit: 10)
        #expect(byAddress.first?.name == "linux")
        #expect(byAddress.first?.host == "lemmy.ml")
    }

    @Test(arguments: ["lemmy.world", "voyager.lemmy.ml"])
    func profileOfAPostAuthor(host: String) async throws {
        let (client, _) = try await LemmyConnector().connect(to: host)
        let post = try #require(try await client.posts(PostQuery(listing: .local, sort: .top(.month), limit: 1)).items.first)

        let profile = try await client.personProfile(id: post.creator.id)
        #expect(profile.person.id == post.creator.id)
        #expect(profile.postCount > 0)

        let posts = try await client.personPosts(id: post.creator.id, cursor: nil)
        #expect(!posts.items.isEmpty)
        #expect(posts.items.allSatisfy { $0.creator.id == post.creator.id })

        let comments = try await client.personComments(id: post.creator.id, cursor: nil)
        #expect(comments.items.allSatisfy { $0.creator.id == post.creator.id && $0.context != nil })
    }

    @Test func badLoginGivesReadableError() async throws {
        let (client, _) = try await LemmyConnector().connect(to: "voyager.lemmy.ml")
        do {
            _ = try await client.login(username: "openlemmy-nonexistent-\(UUID().uuidString.prefix(8))", password: "wrong-password", totp: nil)
            Issue.record("login should fail")
        } catch let error as LemmyError {
            #expect(error.code != nil)
            #expect(error.errorDescription?.isEmpty == false)
        }
    }
}
