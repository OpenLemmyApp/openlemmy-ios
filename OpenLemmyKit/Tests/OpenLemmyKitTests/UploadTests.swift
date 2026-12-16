import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("My uploads")
struct UploadTests {
    private func v3Row(_ alias: String, token: String = "tok-1", day: Int = 1) -> String {
        """
        {"local_image":{"local_user_id":1,"pictrs_alias":"\(alias)","pictrs_delete_token":"\(token)",
        "published":"2026-11-\(String(format: "%02d", day))T10:00:00.5Z"},"person":{"id":1}}
        """
    }

    @Test func v3ListsAndDeletesWithTheListedToken() async throws {
        let host = "uploads.v3.test"
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)
        FakeServer.respond(on: host, json: Data(#"{"images":[\#(v3Row("old.png", day: 1)),\#(v3Row("new.jpeg", token: "tok-2", day: 9))]}"#.utf8))
        let list = try await client.allUploads()
        #expect(list.isComplete)
        #expect(list.uploads.map(\.id) == ["new.jpeg", "old.png"])
        let newest = try #require(list.uploads.first)
        #expect(newest.image.url.absoluteString == "https://\(host)/pictrs/image/new.jpeg")
        #expect(newest.thumbnailURL.absoluteString == "https://\(host)/pictrs/image/new.jpeg?format=webp&thumbnail=256")
        #expect(newest.previewOfPost == nil)

        try await client.deleteImage(newest.image)
        let requests = FakeServer.requests(on: host)
        #expect(requests.count == 2)
        #expect(requests[0].url.absoluteString == "https://\(host)/api/v3/account/list_media?page=1&limit=50")
        #expect(requests[1].url.path() == "/pictrs/image/delete/tok-2/new.jpeg")
    }

    @Test func v3AsksForTheNextPageOnlyAfterAFullOne() async throws {
        let host = "uploads-full.v3.test"
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)
        // One row is unusable; the page still counts as full.
        let rows = (0..<49).map { v3Row("f\($0).png") } + [v3Row("../../api/v3/user/logout")]
        FakeServer.respond(on: host, json: Data(#"{"images":[\#(rows.joined(separator: ","))]}"#.utf8))
        let page = try await client.uploads(cursor: nil)
        #expect(page.items.count == 49)
        #expect(page.nextCursor == "2")
        // The fake server never runs out, so this stops at the limit and drops the repeats.
        let list = try await client.allUploads(maxPages: 3)
        #expect(!list.isComplete)
        #expect(list.uploads.count == 49)
        #expect(FakeServer.requests(on: host).count == 4)
    }

    @Test func v4ListsAndMarksItsOwnPreviews() async throws {
        let host = "uploads.v4.test"
        let client = LemmyV4Client(host: host, token: "t", session: FakeServer.session)
        FakeServer.respond(on: host, json: Data("""
        {"items":[
         {"local_image":{"pictrs_alias":"a.webp","published_at":"2026-11-01T10:00:00Z","person_id":1,"thumbnail_for_post_id":5},
          "person":{"id":1},"post":{"id":5,"name":"A link"}},
         {"local_image":{"pictrs_alias":"b.png","published_at":"2026-11-03T10:00:00Z","person_id":1},"person":{"id":1}}]}
        """.utf8))
        let list = try await client.allUploads()
        #expect(list.uploads.map(\.id) == ["b.png", "a.webp"])
        #expect(list.uploads.map(\.previewOfPost) == [nil, "A link"])
        #expect(list.uploads[0].image.url.absoluteString == "https://\(host)/api/v4/image/b.png")
        #expect(list.uploads[0].thumbnailURL.absoluteString == "https://\(host)/api/v4/image/b.png?file_type=webp&max_size=256")
        _ = try await client.uploads(cursor: "Pb.png")
        let requests = FakeServer.requests(on: host)
        #expect(requests[0].url.absoluteString == "https://\(host)/api/v4/account/media/list?limit=50")
        #expect(requests[1].url.query()?.contains("page_cursor=Pb.png") == true)
    }

    @Test func olderServersAndGuests() async throws {
        let client = LemmyV3Client(host: "uploads-404.v3.test", token: "t", session: FakeServer.session)
        await #expect(throws: LemmyError.unsupported) { try await client.uploads(cursor: nil) }
        await #expect(throws: LemmyError.notLoggedIn) { try await client.authenticated(with: nil).uploads(cursor: nil) }
    }

    @Test func knowsWhichPictureItIs() throws {
        let url = try #require(URL(string: "https://a.test/pictrs/image/x.png"))
        let upload = Upload(image: UploadedImage(url: url, filename: "x.png"), date: .now, thumbnailURL: url)
        #expect(upload.isShown(by: URL(string: "https://A.test/pictrs/image/x.png?format=webp")))
        #expect(!upload.isShown(by: URL(string: "https://b.test/pictrs/image/x.png")))
        #expect(!upload.isShown(by: URL(string: "https://a.test/pictrs/image/y.png")))
        #expect(!upload.isShown(by: nil))
    }
}
