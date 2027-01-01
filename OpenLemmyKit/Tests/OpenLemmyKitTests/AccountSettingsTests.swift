import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Account settings")
struct AccountSettingsTests {
    private func body(_ request: FakeServer.Recorded) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
    }

    private let v3Site = """
    {
      "version": "0.19.22",
      "all_languages": [
        {"id": 0, "code": "und", "name": "Undetermined"},
        {"id": 37, "code": "en", "name": "English"},
        {"id": 39, "code": "eo", "name": "Esperanto"},
        {"id": 123, "code": "tr", "name": "Türkçe"}
      ],
      "discussion_languages": [0, 37, 123],
      "my_user": {
        "local_user_view": {
          "local_user": {
            "email": "me@example.com", "show_nsfw": true, "blur_nsfw": false,
            "show_bot_accounts": false, "default_sort_type": "TopWeek",
            "default_listing_type": "Local", "email_verified": true,
            "send_notifications_to_email": true, "totp_2fa_enabled": false
          },
          "person": {"id": 1, "name": "me", "bot_account": false}
        },
        "discussion_languages": [37]
      }
    }
    """

    @Test func readsV3Settings() async throws {
        let host = "settings-read.v3.test"
        FakeServer.respond(on: host, json: Data(v3Site.utf8))
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)

        let info = try await client.accountSettings()
        let settings = info.settings
        #expect(settings.showNSFW)
        #expect(!settings.blurNSFW)
        #expect(!settings.showBotAccounts)
        #expect(settings.defaultListing == .local)
        #expect(settings.defaultSort == .top(.week))
        #expect(settings.email == "me@example.com")
        #expect(settings.emailVerified)
        #expect(settings.sendNotificationsToEmail)
        #expect(settings.discussionLanguages == [37])
        #expect(settings.privateMessagesEnabled == nil)
        #expect(settings.hidePostsWithMedia == nil)
        // Only the languages the instance allows, in its order.
        #expect(info.languages.map(\.code) == ["und", "en", "tr"])
        #expect(FakeServer.requests(on: host).map { $0.url.path() } == ["/api/v3/site"])
    }

    @Test func readsV4Settings() throws {
        let json = """
        {
          "local_user_view": {
            "local_user": {
              "show_nsfw": false, "blur_nsfw": true, "show_bot_accounts": true,
              "default_post_sort_type": "top", "default_post_time_range_seconds": 86400,
              "default_comment_sort_type": "new", "default_listing_type": "subscribed",
              "email_verified": false, "send_notifications_to_email": false,
              "totp_2fa_enabled": true, "private_messages_enabled": false,
              "hide_posts_with_media": true
            },
            "person": {"id": 1, "name": "me", "bot_account": true}
          },
          "discussion_languages": [0, 37]
        }
        """
        let decoded = try LemmyJSON.decoder.decode(V4.SettingsAccountResponse.self, from: Data(json.utf8))
        let settings = decoded.model
        #expect(!settings.showNSFW)
        #expect(settings.isBotAccount)
        #expect(settings.defaultListing == .subscribed)
        #expect(settings.defaultSort == .top(.day))
        #expect(settings.defaultCommentSort == .new)
        #expect(settings.email == "")
        #expect(settings.twoFactorEnabled)
        #expect(settings.privateMessagesEnabled == false)
        #expect(settings.hidePostsWithMedia == true)
        #expect(settings.discussionLanguages == [0, 37])
    }

    @Test func sortNames() {
        #expect(PostSort(v3: "Hot") == .hot)
        #expect(PostSort(v3: "MostComments") == .mostComments)
        #expect(PostSort(v3: "TopAll") == .top(.all))
        #expect(PostSort(v3: "Something") == nil)
        #expect(PostSort(v4: "new_comments", timeRange: nil) == .newComments)
        #expect(PostSort(v4: "top", timeRange: nil) == .top(.all))
        #expect(PostSort(v4: "top", timeRange: 604_800) == .top(.week))
        #expect(ListingType(lemmy: "ModeratorView") == nil)
    }

    @Test func savesOnlyWhatChangedV3() async throws {
        let host = "settings-save.v3.test"
        FakeServer.respond(on: host, json: Data("{}".utf8))
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)
        let old = AccountSettings(showNSFW: true, email: "me@example.com", discussionLanguages: [37, 0])
        var new = old
        new.blurNSFW = false
        new.defaultSort = .top(.month)
        new.discussionLanguages = [0, 37]  // same set, other order: not a change

        try await client.saveAccountSettings(new, from: old)

        let request = try #require(FakeServer.requests(on: host).first)
        #expect(request.method == "PUT")
        #expect(request.url.path() == "/api/v3/user/save_user_settings")
        let sent = try body(request)
        #expect(Set(sent.keys) == ["blur_nsfw", "default_sort_type"])
        #expect(sent["blur_nsfw"] as? Bool == false)
        #expect(sent["default_sort_type"] as? String == "TopMonth")
    }

    @Test func savesOnlyWhatChangedV4() async throws {
        let host = "settings-save.v4.test"
        FakeServer.respond(on: host, json: Data("{}".utf8))
        let client = LemmyV4Client(host: host, token: "t", session: FakeServer.session)
        let old = AccountSettings(defaultSort: .top(.day), privateMessagesEnabled: true, hidePostsWithMedia: false)
        var new = old
        new.defaultSort = .hot
        new.privateMessagesEnabled = false
        new.email = "  new@example.com "
        new.discussionLanguages = [37]

        try await client.saveAccountSettings(new, from: old)

        let request = try #require(FakeServer.requests(on: host).first)
        #expect(request.url.path() == "/api/v4/account/settings/save")
        let sent = try body(request)
        #expect(Set(sent.keys) == [
            "default_post_sort_type", "default_post_time_range_seconds",
            "private_messages_enabled", "email", "discussion_languages",
        ])
        #expect(sent["default_post_sort_type"] as? String == "hot")
        // Leaving Top clears its time range.
        #expect(sent["default_post_time_range_seconds"] as? Int == 0)
        #expect(sent["email"] as? String == "new@example.com")
        #expect(sent["discussion_languages"] as? [Int] == [37])
    }

    @Test func readsDisplayPreferences() throws {
        func v3(_ extra: String) throws -> DisplayPreferences {
            let json = #"{"my_user":{"local_user_view":{"local_user":{"show_avatars":false,"collapse_bot_comments":true},"person":{"id":1,"name":"me"}\#(extra)}}}"#
            let site = try LemmyJSON.decoder.decode(V3.SettingsSiteResponse.self, from: Data(json.utf8))
            return try site.model().settings.display
        }
        // What a new 0.19 account has: no score, but both counts.
        #expect(try v3(#","local_user_vote_display_mode":{"score":false,"upvotes":true,"downvotes":true}"#)
            == DisplayPreferences(showScores: true, showAvatars: false, collapseBotComments: true))
        #expect(try v3(#","local_user_vote_display_mode":{"score":false,"upvotes":false}"#).showScores == false)
        #expect(try v3("").showScores == nil)

        let json = #"{"local_user_view":{"local_user":{"show_score":false,"show_upvotes":false,"show_avatars":true},"person":{"id":1,"name":"me"}},"keyword_blocks":["spoiler"]}"#
        let v4 = try LemmyJSON.decoder.decode(V4.SettingsAccountResponse.self, from: Data(json.utf8)).model
        #expect(v4.display == DisplayPreferences(showScores: false))
        #expect(v4.blockedKeywords == ["spoiler"])
    }

    @Test func savesDisplayPreferences() async throws {
        let v3 = LemmyV3Client(host: "settings-display.v3.test", token: "t", session: FakeServer.session)
        let v4 = LemmyV4Client(host: "settings-display.v4.test", token: "t", session: FakeServer.session)
        var old = AccountSettings(display: DisplayPreferences(showScores: true), blockedKeywords: ["a b c"])
        var new = old
        new.display = DisplayPreferences(showScores: false, showAvatars: false, collapseBotComments: true)
        new.blockedKeywords = []
        for client in [v3, v4] as [any LemmyClient] {
            FakeServer.respond(on: client.host, json: Data("{}".utf8))
            try await client.saveAccountSettings(new, from: old)
        }
        let sent3 = try body(try #require(FakeServer.requests(on: v3.host).first))
        #expect(Set(sent3.keys) == [
            "show_avatars", "collapse_bot_comments", "show_scores", "show_upvotes", "show_downvotes", "show_upvote_percentage",
        ])
        #expect(sent3["show_downvotes"] as? Bool == false)
        let sent4 = try body(try #require(FakeServer.requests(on: v4.host).first))
        #expect(sent4["show_downvotes"] as? String == "hide")
        #expect(sent4["blocking_keywords"] as? [String] == [], "an empty list clears them")

        old.display.showScores = false
        new = old
        new.display.showScores = true
        try await v3.saveAccountSettings(new, from: old)
        let back = try body(try #require(FakeServer.requests(on: v3.host).last))
        #expect(Set(back.keys) == ["show_upvotes", "show_downvotes"])
    }

    @Test func cleansKeywords() {
        #expect(BlockedKeyword.cleaned("  Spoiler \n", existing: []) == "Spoiler")
        #expect(BlockedKeyword.cleaned("spoiler", existing: ["Spoiler"]) == nil)
        #expect(BlockedKeyword.cleaned("ab", existing: []) == nil)
        #expect(BlockedKeyword.cleaned(String(repeating: "a", count: 51), existing: []) == nil)
    }

    @Test func nothingChangedSendsNothing() async throws {
        let host = "settings-none.v3.test"
        FakeServer.respond(on: host, json: Data("{}".utf8))
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)
        var settings = AccountSettings(email: "a@b.c")
        let old = settings
        settings.email = " a@b.c "
        try await client.saveAccountSettings(settings, from: old)
        #expect(FakeServer.requests(on: host).isEmpty)
    }

    @Test func needSignIn() async {
        let client = LemmyV4Client(host: "settings-guest.test", session: FakeServer.session)
        await #expect(throws: LemmyError.notLoggedIn) { try await client.accountSettings() }
        #expect(FakeServer.requests(on: "settings-guest.test").isEmpty)
    }
}

@Suite("NSFW policy")
struct NSFWPolicyTests {
    private func post(nsfw: Bool, community: Int, communityNSFW: Bool = false) -> Post {
        Post(
            id: community * 10, title: "t", published: .now, isNSFW: nsfw,
            creator: Person(id: 1, name: "a"),
            community: Community(id: community, name: "c\(community)", title: "C", isNSFW: communityNSFW)
        )
    }

    @Test func homeFeedFromJoinedOnly() {
        let policy = NSFWPolicy(accountShowsNSFW: true, frontPageScope: .joined, joinedCommunityIDs: [1])
        #expect(policy.allows(post(nsfw: true, community: 1), in: .frontPage))
        #expect(!policy.allows(post(nsfw: true, community: 2), in: .frontPage))
        // A community marked NSFW counts, even if the post itself is not marked.
        #expect(!policy.allows(post(nsfw: false, community: 3, communityNSFW: true), in: .frontPage))
        #expect(policy.allows(post(nsfw: false, community: 2), in: .frontPage))
        // A community you opened, profiles and search show everything.
        #expect(policy.allows(post(nsfw: true, community: 2), in: .chosen))
        #expect(policy.allows(post(nsfw: true, community: 2), in: .list))
    }

    @Test func homeFeedOffAndAll() {
        let off = NSFWPolicy(accountShowsNSFW: true, showOnFrontPage: false, joinedCommunityIDs: [1])
        #expect(!off.allows(post(nsfw: true, community: 1), in: .frontPage))
        #expect(off.allows(post(nsfw: true, community: 1), in: .chosen))
        #expect(off.allows(post(nsfw: false, community: 1), in: .frontPage))

        // The default once NSFW is on: everything, everywhere.
        let all = NSFWPolicy(accountShowsNSFW: true)
        #expect(all.allows(post(nsfw: true, community: 2), in: .frontPage))

    }

    @Test func accountOffHidesEverywhere() {
        let off = NSFWPolicy(accountShowsNSFW: false, ownPersonID: 7)
        for place in [FeedPlace.frontPage, .list, .chosen] {
            #expect(!off.allows(post(nsfw: true, community: 2), in: place))
            #expect(!off.allows(post(nsfw: false, community: 2, communityNSFW: true), in: place))
            #expect(off.allows(post(nsfw: false, community: 2), in: place))
            // Yours stay, to edit or delete.
            #expect(NSFWPolicy(accountShowsNSFW: false, ownPersonID: 1).allows(post(nsfw: true, community: 2), in: place))
        }
        #expect(off.hides(post(nsfw: false, community: 2, communityNSFW: true).community))
        #expect(!off.hides(post(nsfw: true, community: 2).community))
        #expect(!NSFWPolicy(accountShowsNSFW: true).hides(post(nsfw: true, community: 2)))
    }

    @Test func blur() {
        let nsfw = post(nsfw: true, community: 1)
        let safe = post(nsfw: false, community: 1)
        let everywhere = NSFWPolicy(accountShowsNSFW: true, blurScope: .everywhere, joinedCommunityIDs: [1])
        for place in [FeedPlace.frontPage, .list, .chosen] {
            #expect(everywhere.blurs(nsfw, in: place))
            #expect(!everywhere.blurs(safe, in: place))
        }
        // Joining a community never lifts the blur in the home feed.
        let lists = NSFWPolicy(accountShowsNSFW: true, blurScope: .lists, joinedCommunityIDs: [1])
        #expect(lists.blurs(nsfw, in: .frontPage))
        #expect(lists.blurs(nsfw, in: .list))
        #expect(!lists.blurs(nsfw, in: .chosen))

        let nowhere = NSFWPolicy(accountShowsNSFW: true, blurScope: .nowhere)
        #expect(!nowhere.blurs(nsfw, in: .frontPage))
        #expect(NSFWPolicy.signedOut.blurs(nsfw, in: .chosen))
        // Guests see no NSFW at all.
        #expect(!NSFWPolicy.signedOut.allows(nsfw, in: .frontPage))
        #expect(NSFWPolicy.signedOut.allows(safe, in: .frontPage))
        #expect(!NSFWPolicy.signedOut.allows(nsfw, in: .chosen))
        #expect(NSFWPolicy.signedOut.hides(nsfw))
    }
}
