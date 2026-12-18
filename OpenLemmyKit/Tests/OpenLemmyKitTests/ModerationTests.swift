import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Moderation")
struct ModerationTests {
    private func body(_ request: FakeServer.Recorded) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
    }
    private func last(_ host: String) throws -> FakeServer.Recorded {
        try #require(FakeServer.requests(on: host).last)
    }
    private func fixture(_ name: String, _ list: String) throws -> [String: Any] {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        let root = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        return try #require((root[list] as? [[String: Any]])?.first)
    }
    private func json(_ object: Any) throws -> Data { try JSONSerialization.data(withJSONObject: object) }
    private func v3(_ host: String, token: String? = "t") -> LemmyV3Client {
        LemmyV3Client(host: host, token: token, session: FakeServer.session)
    }
    private func v4(_ host: String, token: String? = "t") -> LemmyV4Client {
        LemmyV4Client(host: host, token: token, session: FakeServer.session)
    }

    // MARK: Posts and comments

    @Test func v3PostActions() async throws {
        let host = "mod-post.v3.test"
        FakeServer.respond(on: host, json: try json(["post_view": fixture("v3_posts", "posts")]))
        let client = v3(host)

        _ = try await client.remove(postID: 5, true, reason: " ")
        #expect(try last(host).url.path() == "/api/v3/post/remove")
        #expect(try body(last(host))["removed"] as? Bool == true)
        #expect(try body(last(host))["reason"] == nil)

        _ = try await client.lock(postID: 5, true)
        #expect(try last(host).url.path() == "/api/v3/post/lock")
        #expect(try body(last(host))["locked"] as? Bool == true)

        _ = try await client.pin(postID: 5, true, in: .community)
        #expect(try last(host).url.path() == "/api/v3/post/feature")
        #expect(try body(last(host))["feature_type"] as? String == "Community")
        _ = try await client.pin(postID: 5, false, in: .instance)
        #expect(try body(last(host))["feature_type"] as? String == "Local")
    }

    @Test func v4ActionsAlwaysCarryAReason() async throws {
        let host = "mod-post.v4.test"
        FakeServer.respond(on: host, json: try json(["post_view": fixture("v4_posts", "items")]))
        let client = v4(host)
        _ = try await client.remove(postID: 5, true, reason: "")
        #expect(try body(last(host))["reason"] as? String == "")
        _ = try await client.lock(postID: 5, true)
        #expect(try body(last(host))["reason"] as? String == "")
        _ = try await client.pin(postID: 5, true, in: .community)
        #expect(try body(last(host))["feature_type"] as? String == "community")
        _ = try await client.pin(postID: 5, true, in: .instance)
        #expect(try body(last(host))["feature_type"] as? String == "local")
    }

    @Test func commentActions() async throws {
        let old = "mod-comment.v3.test", new = "mod-comment.v4.test"
        FakeServer.respond(on: old, json: try json(["comment_view": fixture("v3_comments", "comments")]))
        FakeServer.respond(on: new, json: try json(["comment_view": fixture("v4_comments", "items")]))
        for (client, host) in [(v3(old) as any LemmyClient, old), (v4(new), new)] {
            _ = try await client.remove(commentID: 9, true, reason: "spam")
            #expect(try last(host).url.path().hasSuffix("/comment/remove"))
            #expect(try body(last(host))["comment_id"] as? Int == 9)
            #expect(try body(last(host))["reason"] as? String == "spam")
            _ = try await client.distinguish(commentID: 9, true)
            #expect(try last(host).url.path().hasSuffix("/comment/distinguish"))
            #expect(try body(last(host))["distinguished"] as? Bool == true)
        }
    }

    // MARK: Bans

    @Test func bans() async throws {
        let old = "ban.v3.test", new = "ban.v4.test"
        FakeServer.respond(on: old, json: Data("{}".utf8))
        FakeServer.respond(on: new, json: Data("{}".utf8))
        var ban = CommunityBan(
            personID: 2, communityID: 3, isBanned: true, reason: "spam",
            expires: Date(timeIntervalSince1970: 1_800_000_000.7), includesContent: true)

        try await v3(old).setBan(ban)
        var sent = try body(last(old))
        #expect(sent["remove_data"] as? Bool == true)
        #expect(sent["expires"] as? Int == 1_800_000_000)

        try await v4(new).setBan(ban)
        sent = try body(last(new))
        #expect(sent["remove_or_restore_data"] as? Bool == true)
        #expect(sent["expires_at"] as? Int == 1_800_000_000)

        ban.isBanned = false
        try await v3(old).setBan(ban)
        sent = try body(last(old))
        #expect(sent["ban"] as? Bool == false)
        #expect(sent["remove_data"] == nil, "0.19 would remove the content of somebody being let back in")
        #expect(sent["expires"] == nil)

        try await v4(new).setBan(ban)
        sent = try body(last(new))
        #expect(sent["remove_or_restore_data"] as? Bool == true)
        #expect(sent["expires_at"] == nil)
    }

    @Test func readsWhoIsBanned() throws {
        var view = try fixture("v3_posts", "posts")
        view["creator_banned_from_community"] = true
        #expect(try LemmyJSON.decoder.decode(V3.PostView.self, from: json(view)).model.creator.isBannedFromCommunity)
        view = try fixture("v4_comments", "items")
        view["creator_banned_from_community"] = true
        #expect(try LemmyJSON.decoder.decode(V4.CommentView.self, from: json(view)).model.creator.isBannedFromCommunity)
    }

    // MARK: Reports

    private func postReport(_ fixtureName: String, _ list: String, id: Int, date: String, key: String) throws -> [String: Any] {
        var view = try fixture(fixtureName, list)
        view["post_creator"] = view["creator"]
        view["creator"] = ["id": 77, "name": "reporter"]
        view["post_report"] = [
            "id": id, "reason": "spam", "resolved": false, key: date, "original_post_name": "Old title",
        ] as [String: Any]
        return view
    }
    private func commentReport(_ fixtureName: String, _ list: String, id: Int, date: String, key: String) throws -> [String: Any] {
        var view = try fixture(fixtureName, list)
        view["comment_creator"] = view["creator"]
        view["creator"] = ["id": 77, "name": "reporter"]
        let text = (view["comment"] as? [String: Any])?["content"] ?? ""
        view["comment_report"] = [
            "id": id, "reason": "rude", "resolved": true, key: date, "original_comment_text": text,
        ] as [String: Any]
        return view
    }

    @Test func v3MergesBothReportLists() async throws {
        let host = "reports.v3.test"
        FakeServer.respond(on: host, json: try json([
            "post_reports": [postReport("v3_posts", "posts", id: 4, date: "2026-12-02T00:00:00Z", key: "published")],
            "comment_reports": [commentReport("v3_comments", "comments", id: 4, date: "2026-12-01T00:00:00Z", key: "published")],
        ]))
        let waiting = try await v3(host).reports(communityID: 3, unresolvedOnly: true, cursor: nil)
        #expect(waiting.items.map(\.id) == ["comment-4", "post-4"])
        #expect(waiting.nextCursor == nil)
        #expect(waiting.items[1].reporter.name == "reporter")
        #expect(waiting.items[1].author.name != "reporter")
        #expect(waiting.items[1].wasEdited)
        #expect(!waiting.items[0].wasEdited)
        #expect(waiting.items[0].isResolved)
        let all = try await v3(host).reports(communityID: nil, unresolvedOnly: false, cursor: "2")
        #expect(all.items.map(\.id) == ["post-4", "comment-4"])

        let requests = FakeServer.requests(on: host)
        #expect(Set(requests.map { $0.url.path() }) == ["/api/v3/post/report/list", "/api/v3/comment/report/list"])
        #expect(requests[0].url.query()?.contains("community_id=3") == true)
        #expect(requests.last?.url.query()?.contains("page=2") == true)
    }

    @Test func v4ReadsTheCombinedListAndSkipsOtherKinds() async throws {
        let host = "reports.v4.test"
        var post = try postReport("v4_posts", "items", id: 1, date: "2026-12-01T00:00:00Z", key: "published_at")
        post["type_"] = "post"
        var comment = try commentReport("v4_comments", "items", id: 2, date: "2026-12-02T00:00:00Z", key: "published_at")
        comment["type_"] = "comment"
        FakeServer.respond(on: host, json: try json([
            "items": [post, ["type_": "private_message"], comment, ["type_": "community"]], "next_page": "P2",
        ] as [String: Any]))
        let page = try await v4(host).reports(communityID: nil, unresolvedOnly: true, cursor: nil)
        #expect(page.items.map(\.id) == ["post-1", "comment-2"])
        #expect(page.nextCursor == "P2")
        #expect(try last(host).url.path() == "/api/v4/report/list")
    }

    @Test func resolvesAndCounts() async throws {
        let old = "resolve.v3.test", new = "resolve.v4.test"
        FakeServer.respond(on: old, json: Data(#"{"post_reports":2,"comment_reports":3}"#.utf8))
        FakeServer.respond(on: new, json: Data(#"{"notification_count":1,"report_count":4}"#.utf8))
        #expect(try await v3(old).moderationCounts() == ModerationCounts(reports: 5))
        #expect(try await v4(new).moderationCounts() == ModerationCounts(reports: 4))
        FakeServer.respond(on: new, json: Data(#"{"notification_count":1,"pending_follow_count":2}"#.utf8))
        #expect(try await v4(new).moderationCounts() == ModerationCounts(reports: 0, pendingFollowers: 2))

        let post = try LemmyJSON.decoder.decode(V3.PostView.self, from: json(fixture("v3_posts", "posts"))).model
        let person = post.creator
        let report = Report(
            reportID: 8, subject: .post(post), community: post.community, reason: "", published: .now, reporter: person)
        for (client, host) in [(v3(old) as any LemmyClient, old), (v4(new), new)] {
            try await client.resolve(report, true)
            #expect(try last(host).method == "PUT")
            #expect(try last(host).url.path().hasSuffix("/post/report/resolve"))
            #expect(try body(last(host))["report_id"] as? Int == 8)
        }
    }

    // MARK: The community

    @Test func editingSendsOnlyWhatChanged() async throws {
        let old = "edit-community.v3.test", new = "edit-community.v4.test"
        FakeServer.respond(on: old, json: Data("{}".utf8))
        FakeServer.respond(on: new, json: Data("{}".utf8))
        let before = CommunityDraft(name: "c", title: "T", summary: "s", sidebar: "long")
        var after = before
        after.sidebar = ""
        after.isNSFW = true
        try await v3(old).editCommunity(id: 3, after, from: before)
        #expect(try last(old).method == "PUT")
        #expect(try Set(body(last(old)).keys) == ["community_id", "description", "nsfw"])
        #expect(try body(last(old))["description"] as? String == "")
        try await v4(new).editCommunity(id: 3, after, from: before)
        #expect(try Set(body(last(new)).keys) == ["community_id", "sidebar", "nsfw"])
    }

    @Test func createsAndDeletes() async throws {
        let old = "new-community.v3.test", new = "new-community.v4.test"
        FakeServer.respond(on: old, json: Data(#"{"community_view":{"community":{"id":3,"name":"cats"}}}"#.utf8))
        FakeServer.respond(on: new, json: Data(#"{"community_view":{"community":{"id":3,"name":"cats"}}}"#.utf8))
        let draft = CommunityDraft(name: "cats", title: " Cats ", summary: "Only cats")
        #expect(try await v3(old).createCommunity(draft).id == 3)
        #expect(try body(last(old))["title"] as? String == "Cats")
        #expect(try body(last(old))["summary"] == nil)
        #expect(try await v4(new).createCommunity(draft).name == "cats")
        #expect(try body(last(new))["summary"] as? String == "Only cats")

        try await v3(old).deleteCommunity(id: 3, true)
        #expect(try last(old).method == "POST")
        #expect(try last(old).url.path() == "/api/v3/community/delete")
        try await v4(new).deleteCommunity(id: 3, false)
        #expect(try last(new).method == "DELETE")
        #expect(try last(new).url.path() == "/api/v4/community")
        #expect(try body(last(new))["deleted"] as? Bool == false)
    }

    @Test func moderatorsAndTransfer() async throws {
        let old = "mods.v3.test", new = "mods.v4.test"
        let answer = Data(#"{"moderators":[{"moderator":{"id":1,"name":"a"}},{"moderator":{"id":2,"name":"b"}}]}"#.utf8)
        FakeServer.respond(on: old, json: answer)
        FakeServer.respond(on: new, json: answer)
        for (client, host) in [(v3(old) as any LemmyClient, old), (v4(new), new)] {
            #expect(try await client.setModerator(personID: 2, communityID: 3, true).map(\.name) == ["a", "b"])
            #expect(try last(host).url.path().hasSuffix("/community/mod"))
            try await client.transferCommunity(id: 3, to: 2)
            #expect(try last(host).url.path().hasSuffix("/community/transfer"))
            #expect(try body(last(host))["person_id"] as? Int == 2)
        }
    }

    @Test func pictures() async throws {
        let old = "community-image.v3.test", new = "community-image.v4.test"
        FakeServer.respond(on: old, json: Data("{}".utf8))
        FakeServer.respond(on: new, json: Data(#"{"image_url":"https://x.test/a.png","filename":"a.png"}"#.utf8))
        try await v3(old).removeCommunityImage(.icon, communityID: 3)
        #expect(try body(last(old))["icon"] as? String == "")
        #expect(try body(last(old))["banner"] == nil)
        try await v4(new).setCommunityImage(.banner, communityID: 3, data: Data([1]), filename: "a.png", mimeType: "image/png")
        #expect(try last(new).url.absoluteString == "https://\(new)/api/v4/community/banner?id=3")
        try await v4(new).removeCommunityImage(.icon, communityID: 3)
        #expect(try last(new).method == "DELETE")
        #expect(try last(new).url.absoluteString == "https://\(new)/api/v4/community/icon?id=3")
    }

    @Test func guestsAreStoppedBeforeAnyRequest() async throws {
        let hosts = ["mod-guest.v3.test", "mod-guest.v4.test"]
        for client in [v3(hosts[0], token: nil) as any LemmyClient, v4(hosts[1], token: nil)] {
            await #expect(throws: LemmyError.self) { _ = try await client.remove(postID: 1, true, reason: "") }
            await #expect(throws: LemmyError.self) { try await client.deleteCommunity(id: 1, true) }
            await #expect(throws: LemmyError.self) { _ = try await client.reports(communityID: nil, unresolvedOnly: true, cursor: nil) }
            #expect(try await client.moderationCounts() == ModerationCounts())
            await #expect(throws: LemmyError.self) { _ = try await client.votes(postID: 1, cursor: nil) }
        }
        for host in hosts { #expect(FakeServer.requests(on: host).isEmpty) }
    }

    // MARK: Votes

    @Test func whoVoted() async throws {
        let old = "votes.v3.test", new = "votes.v4.test"
        FakeServer.respond(on: old, json: Data(#"""
            {"post_likes":[{"creator":{"id":1,"name":"a"},"creator_banned_from_community":true,"score":-1},
                           {"creator":{"id":2,"name":"b"},"score":1}]}
            """#.utf8))
        let first = try await v3(old).votes(postID: 7, cursor: nil)
        #expect(first.items.map(\.isUpvote) == [false, true])
        #expect(first.items.first?.voter.isBannedFromCommunity == true)
        #expect(first.nextCursor == nil)
        #expect(try last(old).url.path() == "/api/v3/post/like/list")
        #expect(try last(old).url.query()?.contains("post_id=7") == true)

        FakeServer.respond(on: old, json: Data(#"{"comment_likes":[]}"#.utf8))
        _ = try await v3(old).votes(commentID: 9, cursor: "3")
        #expect(try last(old).url.path() == "/api/v3/comment/like/list")
        #expect(try last(old).url.query()?.contains("page=3") == true)

        FakeServer.respond(on: new, json: Data(#"""
            {"items":[{"creator":{"id":1,"name":"a"},"creator_banned":false,"creator_banned_from_community":false,
                       "is_upvote":true}],"next_page":"N"}
            """#.utf8))
        let page = try await v4(new).votes(commentID: 9, cursor: "C")
        #expect(page.items.map(\.voter.name) == ["a"])
        #expect(page.items.first?.isUpvote == true)
        #expect(page.nextCursor == "N")
        #expect(try last(new).url.path() == "/api/v4/comment/like/list")
        #expect(try last(new).url.query()?.contains("page_cursor=C") == true)
    }

    // MARK: Lemmy 1.0 only

    @Test func lockWarnAndModeratorEdit() async throws {
        let host = "mod-v4.test"
        FakeServer.respond(on: host, json: try json(["comment_view": fixture("v4_comments", "items")]))
        let client = v4(host)
        _ = try await client.lock(commentID: 9, true, reason: "heated")
        #expect(try last(host).url.path() == "/api/v4/comment/lock")
        #expect(try body(last(host))["reason"] as? String == "heated")
        try await client.warn(commentID: 9, reason: "be kind")
        #expect(try last(host).url.path() == "/api/v4/comment/warn")
        #expect(try body(last(host))["comment_id"] as? Int == 9)

        FakeServer.respond(on: host, json: try json(["post_view": fixture("v4_posts", "items")]))
        try await client.warn(postID: 5, reason: "off topic")
        #expect(try last(host).url.path() == "/api/v4/post/warn")
        _ = try await client.moderatorEdit(postID: 5, isNSFW: true, tagIDs: [])
        #expect(try last(host).method == "PUT")
        #expect(try last(host).url.path() == "/api/v4/post/mod_edit")
        // An empty list takes every tag off; leaving it out would keep them.
        #expect(try body(last(host))["tags"] as? [Int] == [])
        #expect(try body(last(host))["nsfw"] as? Bool == true)

        let old = v3("mod-v3-only.test")
        await #expect(throws: LemmyError.self) { _ = try await old.lock(commentID: 9, true, reason: "") }
        await #expect(throws: LemmyError.self) { try await old.report(communityID: 3, reason: "x") }
        #expect(FakeServer.requests(on: "mod-v3-only.test").isEmpty)
    }

    @Test func readsLockedComments() throws {
        var raw = try fixture("v4_comments", "items")
        var comment = try #require(raw["comment"] as? [String: Any])
        comment["locked"] = true
        raw["comment"] = comment
        #expect(try LemmyJSON.decoder.decode(V4.CommentView.self, from: json(raw)).model.isLocked)
    }

    @Test func tags() async throws {
        let host = "tags.v4.test"
        FakeServer.respond(on: host, json: Data(#"""
            {"id":4,"ap_id":"https://x.test/c/a/tag/news","name":"news","display_name":"News","summary":null,
             "community_id":3,"published_at":"2026-12-01T00:00:00Z","deleted":false,"color":"color07"}
            """#.utf8))
        let client = v4(host)
        let made = try await client.createTag(communityID: 3, TagDraft(name: "news", displayName: " News ", colorIndex: 7))
        #expect(made.id == 4)
        #expect(made.colorIndex == 7)
        #expect(try body(last(host))["display_name"] as? String == "News")
        #expect(try body(last(host))["summary"] == nil)
        #expect(try body(last(host))["color"] as? String == "color07")

        _ = try await client.editTag(id: 4, TagDraft(name: "news", colorIndex: 12))
        #expect(try last(host).method == "PUT")
        // Empty text clears the label.
        #expect(try body(last(host))["display_name"] as? String == "")
        #expect(try body(last(host))["color"] as? String == "color10")
        #expect(try body(last(host))["name"] == nil)

        try await client.deleteTag(id: 4, true)
        #expect(try last(host).method == "DELETE")
        #expect(try body(last(host))["delete"] as? Bool == true)

        #expect(TagDraft(made).displayName == "News")
        #expect(TagDraft.isValidName("world_news"))
        #expect(!TagDraft.isValidName("World news"))
    }

    @Test func joinRequests() async throws {
        let host = "pending.v4.test"
        FakeServer.respond(on: host, json: Data(#"""
            {"items":[{"person":{"id":1,"name":"a"},"community":{"id":3,"name":"club"},"is_new_instance":true,
                       "follow_state":"approval_required"},
                      {"person":{"id":2,"name":"b"},"community":{"id":3,"name":"club"},"is_new_instance":false,
                       "follow_state":"denied"}],"next_page":null}
            """#.utf8))
        let client = v4(host)
        let page = try await client.pendingFollowers(waitingOnly: true, cursor: nil)
        #expect(page.items.map(\.state) == [.waiting, .denied])
        #expect(page.items.first?.isNewInstance == true)
        #expect(page.items.first?.id == "3-1")
        #expect(try last(host).url.query()?.contains("unread_only=true") == true)

        FakeServer.respond(on: host, json: Data(#"{"success":true}"#.utf8))
        try await client.approve(followerID: 1, communityID: 3, true)
        #expect(try last(host).url.path() == "/api/v4/community/pending_follows/approve")
        #expect(try body(last(host))["follower_id"] as? Int == 1)
        #expect(try body(last(host))["approve"] as? Bool == true)

        try await client.report(communityID: 3, reason: "spam")
        #expect(try last(host).url.path() == "/api/v4/community/report")
    }

    @Test func visibility() async throws {
        let host = "visibility.v4.test"
        FakeServer.respond(on: host, json: Data("{}".utf8))
        let before = CommunityDraft(name: "c", title: "T")
        var after = before
        after.visibility = .private
        try await v4(host).editCommunity(id: 3, after, from: before)
        #expect(try Set(body(last(host)).keys) == ["community_id", "visibility"])
        #expect(try body(last(host))["visibility"] as? String == "private")
    }

    @Test func namesAndRights() {
        #expect(CommunityDraft.isValidName("open_lemmy2"))
        for name in ["ab", "Cats", "my cats", "çiçek", String(repeating: "a", count: 21)] {
            #expect(!CommunityDraft.isValidName(name))
        }
    }
}
