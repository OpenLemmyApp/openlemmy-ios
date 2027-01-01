import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Settings backup")
struct SettingsBackupTests {
    private let v3File = Data("""
    {"display_name":"Old Name","bio":null,"avatar":"https://a.test/x.png","matrix_id":null,"bot_account":false,
     "settings":{"id":1,"person_id":2,"email":"me@example.org","show_nsfw":true,"theme":"darkly",
      "default_sort_type":"New","default_listing_type":"All","admin":true,"gone_field":true},
     "vote_display_mode_settings":{"local_user_id":1,"score":false,"upvotes":true},
     "followed_communities":["https://a.test/c/one","https://a.test/c/one","javascript:alert(1)","not a url"],
     "saved_posts":["https://a.test/post/1"],"saved_comments":[],
     "blocked_communities":[],"blocked_users":["https://a.test/u/x"],"blocked_instances":["bad.test"]}
    """.utf8)

    private let v4File = Data("""
    {"display_name":null,"bio":"Hi","settings":{"show_nsfw":true,"default_post_sort_type":"new","default_listing_type":"all"},
     "followed_communities":[],"blocked_instances_communities":["bad.test"],"blocked_instances_persons":["bad.test","worse.test"],
     "blocking_keywords":["b","c"],"discussion_languages":["en"]}
    """.utf8)

    private func account(_ localUser: String, extra: String = "") throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: Data("""
        {"local_user_view":{"person":{"id":9,"display_name":"Mine","bio":"My bio","matrix_user_id":"@me:m.test"},
         "local_user":\(localUser),"local_user_vote_display_mode":{"local_user_id":8,"score":true,"upvotes":false}}\(extra)}
        """.utf8))
    }

    private let v3User = #"{"id":8,"person_id":9,"show_nsfw":false,"theme":"browser","default_sort_type":"Active","default_listing_type":"Local","admin":false,"new_field":true}"#
    private let v4User = #"{"id":8,"person_id":9,"show_nsfw":false,"theme":"browser","default_post_sort_type":"active","default_listing_type":"local","admin":false}"#

    @Test func describesAFileAndDropsTheEmail() throws {
        let backup = try SettingsBackup(file: v3File)
        #expect(backup.displayName == "Old Name")
        #expect(backup.communityCount == 2)
        #expect(backup.savedPostCount == 1)
        #expect(backup.blockedPersonCount == 1)
        #expect(backup.blockedInstanceCount == 1)
        #expect(backup.parts == Set(SettingsBackup.Part.allCases))
        let text = try #require(String(data: try backup.fileData(), encoding: .utf8))
        #expect(!text.contains("me@example.org"))
        #expect(text.contains("https://a.test/c/one"))
        #expect(try SettingsBackup(file: backup.fileData()) == backup)
        #expect(try SettingsBackup(file: v4File).blockedInstanceCount == 2)
    }

    @Test(arguments: ["", "[]", "{}", #"{"name":"x"}"#, "PNG"])
    func refusesOtherFiles(_ text: String) {
        #expect(throws: SettingsBackup.Problem.notABackup) { try SettingsBackup(file: Data(text.utf8)) }
    }

    @Test func laysTheFileOverTheInstancesOwnSettings() throws {
        let body = try #require(try SettingsBackup(file: v3File)
            .request(restoring: Set(SettingsBackup.Part.allCases), account: account(v3User), on: .v3).object)
        #expect(body["display_name"] == .string("Old Name"))
        // Missing in the file: Lemmy 0.19 would clear them.
        #expect(body["bio"] == .string("My bio"))
        #expect(body["matrix_id"] == .string("@me:m.test"))
        #expect(body["settings"]?.object == [
            "id": .int(8), "person_id": .int(9), "show_nsfw": .bool(false), "theme": .string("darkly"),
            "default_sort_type": .string("New"), "default_listing_type": .string("All"),
            "admin": .bool(false), "new_field": .bool(true),
        ])
        // The file has NSFW on; it can only be turned on at the instance's website.
        #expect(body["vote_display_mode_settings"]?.object == ["local_user_id": .int(8), "score": .bool(false), "upvotes": .bool(true)])
        #expect(body["followed_communities"] == .array([.string("https://a.test/c/one")]))
        #expect(body["blocked_instances"] == .array([.string("bad.test")]))
    }

    @Test func onlyTheChosenPartsChange() throws {
        let body = try #require(try SettingsBackup(file: v3File)
            .request(restoring: [.communities], account: account(v3User), on: .v3).object)
        #expect(Set(body.keys) == ["display_name", "bio", "matrix_id", "followed_communities"])
        #expect(body["display_name"] == .string("Mine"))
    }

    @Test func movesBetweenVersions() throws {
        let all = Set(SettingsBackup.Part.allCases)
        let up = try #require(try SettingsBackup(file: v3File)
            .request(restoring: all, account: account(v4User, extra: #","keyword_blocks":["a","b"]"#), on: .v4).object)
        #expect(up["settings"]?.object?["show_nsfw"] == .bool(false))
        #expect(up["settings"]?.object?["default_listing_type"] == .string("local"), "spelled differently, so left alone")
        #expect(up["blocked_instances_communities"] == .array([.string("bad.test")]))
        #expect(up["blocked_instances"] == nil)
        #expect(up["blocking_keywords"] == nil)

        let same = try #require(try SettingsBackup(file: v4File)
            .request(restoring: all, account: account(v4User, extra: #","keyword_blocks":["a","b"]"#), on: .v4).object)
        #expect(same["blocking_keywords"] == .array([.string("a"), .string("b"), .string("c")]))
        #expect(same["settings"]?.object?["default_listing_type"] == .string("all"))

        let down = try #require(try SettingsBackup(file: v4File)
            .request(restoring: all, account: account(v3User), on: .v3).object)
        #expect(down["settings"]?.object?["default_listing_type"] == .string("Local"))
        #expect(down["settings"]?.object?["default_post_sort_type"] == nil)
        #expect(down["blocked_instances"] == .array([.string("bad.test")]))
        #expect(down["blocking_keywords"] == nil)
    }

    @Test func refusesTooManyItems() throws {
        let many = (0...SettingsBackup.itemLimit).map { #""https://a.test/post/\#($0)""# }.joined(separator: ",")
        let backup = try SettingsBackup(file: Data(#"{"settings":{},"saved_posts":[\#(many)]}"#.utf8))
        let account = try account(v3User)
        #expect(throws: SettingsBackup.Problem.tooManyItems) { try backup.request(restoring: [.saved], account: account, on: .v3) }
        _ = try backup.request(restoring: [.settings], account: account, on: .v3)
    }

    @Test func callsTheRightPlaces() async throws {
        let cases: [(any LemmyClient, String, String)] = [
            (LemmyV3Client(host: "backup.v3.test", token: "t", session: FakeServer.session), "backup.v3.test", "/api/v3/user/export_settings"),
            (LemmyV4Client(host: "backup.v4.test", token: "t", session: FakeServer.session), "backup.v4.test", "/api/v4/account/settings/export"),
        ]
        for (client, host, path) in cases {
            FakeServer.respond(on: host, json: v3File)
            #expect(try await client.exportSettings().communityCount == 2)
            let request = try #require(FakeServer.requests(on: host).first)
            #expect(request.method == "GET")
            #expect(request.url.path() == path)
        }
        // One canned answer serves both the account and the import.
        FakeServer.respond(on: "backup.v4.test", json: try JSONEncoder().encode(account(v4User)))
        try await cases[1].0.importSettings(SettingsBackup(file: v3File), parts: [.communities])
        let requests = FakeServer.requests(on: "backup.v4.test").suffix(2)
        #expect(requests.map { $0.url.path() } == ["/api/v4/account", "/api/v4/account/settings/import"])
        #expect(requests.last?.method == "POST")

        FakeServer.respond(on: "backup.v3.test", json: try JSONEncoder().encode(JSONValue.object(["my_user": account(v3User)])))
        try await cases[0].0.importSettings(SettingsBackup(file: v3File), parts: [.communities])
        #expect(FakeServer.requests(on: "backup.v3.test").last?.url.path() == "/api/v3/user/import_settings")
    }

    @Test func explainsTheDailyLimit() async throws {
        let host = "backup-limit.v3.test"
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)
        FakeServer.respond(on: host, status: 400, json: Data(#"{"error":"rate_limit_error"}"#.utf8))
        await #expect(throws: LemmyError.server(code: "settings_backup_limit", message: nil, status: 400)) {
            try await client.exportSettings()
        }
        FakeServer.respond(on: host, status: 429, json: Data("slow down".utf8))
        await #expect(throws: LemmyError.server(code: "settings_backup_limit", message: nil, status: 429)) {
            try await client.exportSettings()
        }
    }
}
