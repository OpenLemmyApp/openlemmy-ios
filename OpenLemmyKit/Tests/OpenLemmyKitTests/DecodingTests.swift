import Foundation
import Testing
@testable import OpenLemmyKit

private func fixture<T: Decodable>(_ name: String, as type: T.Type = T.self) throws -> T {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try LemmyJSON.decoder.decode(T.self, from: Data(contentsOf: url))
}

@Suite("API v3 decoding")
struct V3DecodingTests {
    @Test func postsDecodeAndMap() throws {
        let response: V3.GetPostsResponse = try fixture("v3_posts")
        #expect(response.posts.count == 2)
        #expect(response.next_page != nil)

        let post = response.posts[0].model
        #expect(post.id == 55607913)
        #expect(post.title == "Participation Trophy")
        #expect(post.community.fullName == "lemmyshitpost@lemmy.world")
        #expect(post.creator.name == "user1")
        #expect(post.score == 21)
        #expect(post.commentCount == 4)
        #expect(post.myVote == .none)
        #expect(post.imageSize == ImageSize(width: 385, height: 512))
        #expect(post.body == nil, "empty bodies become nil")
        #expect(post.subscription == .notSubscribed)
        if case .image = post.media {} else {
            Issue.record("expected an image post, got \(post.media)")
        }
    }

    @Test func commentsDecodeAndMap() throws {
        let response: V3.GetCommentsResponse = try fixture("v3_comments")
        let comments = response.comments.map(\.model)
        #expect(!comments.isEmpty)
        #expect(comments.allSatisfy { $0.depth == 0 && $0.parentID == nil })
    }

    @Test func anonymousSite() throws {
        let site: V3.GetSiteResponse = try fixture("v3_site")
        let info = site.model(host: "lemmy.world")
        #expect(info.apiVersion == .v3)
        #expect(info.version.hasPrefix("0.19"))
        #expect(site.my_user == nil)
    }

    @Test func loggedInSite() throws {
        let site: V3.GetSiteResponse = try fixture("v3_site_logged_in")
        let info = site.model(host: "example.org")
        #expect(info.registrationMode == .requireApplication)
        #expect(info.allowsNSFW)
        #expect(info.captchaEnabled)
        #expect(info.applicationQuestion == "Why join?")
        #expect(info.activeUsersMonth == 1234)

        let me = try #require(site.my_user?.model)
        #expect(me.person.name == "tester")
        #expect(me.isAdmin)
        #expect(me.showNSFW)
        #expect(!me.blurNSFW)
        #expect(me.follows.map(\.name) == ["swift"])
        #expect(me.blockedCommunityIDs == [9])
        #expect(me.blockedPersonIDs == [99])
        #expect(me.blockedPeople.first?.name == "troll")
        #expect(me.blockedCommunities.first?.name == "spam")
    }
}

@Suite("API v4 decoding")
struct V4DecodingTests {
    @Test func postsDecodeAndMap() throws {
        let response: V4.Paged<V4.PostView> = try fixture("v4_posts")
        #expect(response.items.count == 2)
        let post = response.items[0].model
        #expect(post.id == 30945)
        #expect(post.score == 1)
        #expect(post.upvotes == 1)
        #expect(post.commentCount == 0)
        #expect(post.community.name == "pubtest0906")
        #expect(post.community.subscribers == 5)
        #expect(post.myVote == .none)
        #expect(!post.isSaved)
        #expect(post.media == .none)
    }

    @Test func commentsDecodeAndBuildTree() throws {
        let response: V4.Paged<V4.CommentView> = try fixture("v4_comments")
        let comments = response.items.map(\.model)
        #expect(comments.count == 6)
        let deep = try #require(comments.first { $0.id == 12717 })
        #expect(deep.parentID == 7648)
        #expect(deep.depth == 5)

        let tree = CommentTree.build(comments)
        // 7628 → 7643 → 7648 → 12717 chain stays nested; the others become roots.
        let flat = CommentTree.flatten(tree)
        #expect(flat.count == comments.count)
        let chainRoot = try #require(tree.first { $0.id == 7628 })
        #expect(chainRoot.children.map(\.id) == [7643])
        #expect(chainRoot.descendantCount == 3)
    }

    @Test func site() throws {
        let site: V4.GetSiteResponse = try fixture("v4_site")
        let info = site.model(host: "voyager.lemmy.ml")
        #expect(info.apiVersion == .v4)
        #expect(info.name == "Voyager")
        #expect(info.registrationMode == .open)
        #expect(info.allowsNSFW)
    }

    @Test func myUser() throws {
        let info: V4.MyUserInfo = try fixture("v4_my_user")
        let me = info.model
        #expect(me.person.displayName == "Tester")
        #expect(me.person.fullName == "tester@example.org")
        #expect(!me.showNSFW)
        #expect(me.blurNSFW)
        #expect(me.follows.first?.subscribers == 120)
        #expect(me.blockedCommunityIDs == [9])
        #expect(me.blockedPersonIDs == [99])
        #expect(me.blockedPeople.first?.name == "troll")
        #expect(me.blockedCommunities.first?.name == "spam")
    }
}
