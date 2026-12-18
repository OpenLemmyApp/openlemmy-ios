import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import OpenLemmyKit

// MARK: - A fake server

/// Answers requests from canned responses and records what the client sent.
/// Each test uses its own host, so tests can run in parallel.
final class FakeServer: URLProtocol, @unchecked Sendable {
    struct Recorded: Sendable {
        let method: String
        let url: URL
        let headers: [String: String]
        let body: Data
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var responses: [String: (Int, Data)] = [:]
    nonisolated(unsafe) private static var recorded: [String: [Recorded]] = [:]

    static func respond(on host: String, status: Int = 200, json: Data) {
        lock.withLock { responses[host] = (status, json) }
    }

    static func requests(on host: String) -> [Recorded] {
        lock.withLock { recorded[host] ?? [] }
    }

    static var session: URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FakeServer.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let host = request.url?.host() ?? ""
        var body = request.httpBody ?? Data()
        if body.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                body.append(buffer, count: count)
            }
            stream.close()
        }
        let record = Recorded(
            method: request.httpMethod ?? "GET", url: request.url!,
            headers: request.allHTTPHeaderFields ?? [:], body: body
        )
        let (status, data) = Self.lock.withLock {
            Self.recorded[host, default: []].append(record)
            return Self.responses[host] ?? (404, Data())
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private func fixtureJSON(_ name: String) throws -> Any {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try JSONSerialization.jsonObject(with: Data(contentsOf: url))
}

/// `{"post_view": <first post of the fixture>}` and the like.
private func wrapped(_ key: String, fixture: String, list: String) throws -> Data {
    let root = try #require(try fixtureJSON(fixture) as? [String: Any])
    let first = try #require((root[list] as? [Any])?.first)
    return try JSONSerialization.data(withJSONObject: [key: first])
}

private func jsonBody(_ request: FakeServer.Recorded) throws -> [String: Any] {
    try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
}

// MARK: - Requests

@Suite("Writing requests")
struct WritingRequestTests {
    @Test func v3CreatePostSendsTrimmedTitleAndSkipsEmptyFields() async throws {
        let host = "create-post.v3.test"
        FakeServer.respond(on: host, json: try wrapped("post_view", fixture: "v3_posts", list: "posts"))
        let client = LemmyV3Client(host: host, token: "secret", session: FakeServer.session)

        let draft = PostDraft(communityID: 7, title: "  Hello there  ", url: URL(string: "https://example.org/a"), body: "  ")
        _ = try await client.createPost(draft)

        let request = try #require(FakeServer.requests(on: host).first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://\(host)/api/v3/post")
        #expect(request.headers["Authorization"] == "Bearer secret")
        let body = try jsonBody(request)
        #expect(body["name"] as? String == "Hello there")
        #expect(body["community_id"] as? Int == 7)
        #expect(body["url"] as? String == "https://example.org/a")
        #expect(body["nsfw"] as? Bool == false)
        #expect(body["body"] == nil, "a blank body is left out")
    }

    @Test func v3DeleteUsesTheDeleteRoutes() async throws {
        let host = "delete.v3.test"
        FakeServer.respond(on: host, json: try wrapped("comment_view", fixture: "v3_comments", list: "comments"))
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)

        _ = try await client.deleteComment(id: 5, true)

        let request = try #require(FakeServer.requests(on: host).first)
        #expect(request.method == "POST")
        #expect(request.url.path() == "/api/v3/comment/delete")
        let body = try jsonBody(request)
        #expect(body["comment_id"] as? Int == 5)
        #expect(body["deleted"] as? Bool == true)
    }

    @Test func v4DeleteUsesHTTPDelete() async throws {
        let host = "delete.v4.test"
        FakeServer.respond(on: host, json: try wrapped("post_view", fixture: "v4_posts", list: "items"))
        let client = LemmyV4Client(host: host, token: "t", session: FakeServer.session)

        _ = try await client.deletePost(id: 9, true)

        let request = try #require(FakeServer.requests(on: host).first)
        #expect(request.method == "DELETE")
        #expect(request.url.path() == "/api/v4/post")
        #expect(try jsonBody(request)["post_id"] as? Int == 9)
    }

    @Test func v4EditComment() async throws {
        let host = "edit.v4.test"
        FakeServer.respond(on: host, json: try wrapped("comment_view", fixture: "v4_comments", list: "items"))
        let client = LemmyV4Client(host: host, token: "t", session: FakeServer.session)

        _ = try await client.editComment(id: 3, content: "fixed typo")

        let request = try #require(FakeServer.requests(on: host).first)
        #expect(request.method == "PUT")
        #expect(request.url.path() == "/api/v4/comment")
        #expect(try jsonBody(request)["content"] as? String == "fixed typo")
    }

    @Test func writingNeedsAToken() async throws {
        let client = LemmyV3Client(host: "guest.v3.test", token: nil, session: FakeServer.session)
        await #expect(throws: LemmyError.notLoggedIn) {
            try await client.createPost(PostDraft(communityID: 1, title: "Hello"))
        }
        #expect(FakeServer.requests(on: "guest.v3.test").isEmpty, "nothing is sent for guests")
    }

    @Test func v3UploadGoesToPictrs() async throws {
        let host = "upload.v3.test"
        FakeServer.respond(on: host, json: Data(#"{"msg":"ok","files":[{"file":"abc.jpg","delete_token":"d"}]}"#.utf8))
        let client = LemmyV3Client(host: host, token: "secret", session: FakeServer.session)

        let uploaded = try await client.uploadImage(Data([1, 2, 3]), filename: "image.jpg", mimeType: "image/jpeg")

        #expect(uploaded.url.absoluteString == "https://\(host)/pictrs/image/abc.jpg")
        #expect(uploaded.filename == "abc.jpg")
        #expect(uploaded.deleteToken == "d")
        let request = try #require(FakeServer.requests(on: host).first)
        #expect(request.method == "POST")
        #expect(request.url.path() == "/pictrs/image")
        #expect(request.headers["Authorization"] == "Bearer secret")
        #expect(request.headers["Content-Type"]?.hasPrefix("multipart/form-data; boundary=") == true)
        let text = String(decoding: request.body, as: UTF8.self)
        #expect(text.contains(#"name="images[]"; filename="image.jpg""#))
        #expect(text.contains("Content-Type: image/jpeg"))
    }

    @Test func v4UploadReturnsImageURL() async throws {
        let host = "upload.v4.test"
        FakeServer.respond(on: host, json: Data(#"{"image_url":"https://upload.v4.test/api/v4/image/x.png","filename":"x.png"}"#.utf8))
        let client = LemmyV4Client(host: host, token: "t", session: FakeServer.session)

        let uploaded = try await client.uploadImage(Data([1]), filename: "image.png", mimeType: "image/png")

        #expect(uploaded.url.absoluteString == "https://upload.v4.test/api/v4/image/x.png")
        #expect(uploaded.filename == "x.png")
        #expect(FakeServer.requests(on: host).first?.url.path() == "/api/v4/image")
    }

    @Test func v3DeleteUsesThePictrsToken() async throws {
        let host = "delete-image.v3.test"
        FakeServer.respond(on: host, status: 204, json: Data())
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)

        try await client.deleteImage(UploadedImage(
            url: URL(string: "https://\(host)/pictrs/image/abc.jpg")!, filename: "abc.jpg", deleteToken: "tok-1"))

        let request = try #require(FakeServer.requests(on: host).first)
        #expect(request.method == "GET")
        #expect(request.url.path() == "/pictrs/image/delete/tok-1/abc.jpg")
    }

    @Test func v4DeleteUsesAccountMedia() async throws {
        let host = "delete-image.v4.test"
        FakeServer.respond(on: host, json: Data(#"{"success":true}"#.utf8))
        let client = LemmyV4Client(host: host, token: "t", session: FakeServer.session)

        try await client.deleteImage(UploadedImage(url: URL(string: "https://\(host)/x")!, filename: "x.png"))

        let request = try #require(FakeServer.requests(on: host).first)
        #expect(request.method == "DELETE")
        #expect(request.url.path() == "/api/v4/account/media")
        #expect(try jsonBody(request)["filename"] as? String == "x.png")
    }

    @Test func unsafeFileNamesFromTheServerAreRejected() async throws {
        let host = "evil-upload.v3.test"
        FakeServer.respond(on: host, json: Data(#"{"msg":"ok","files":[{"file":"../../api/v3/user/delete_account","delete_token":"d"}]}"#.utf8))
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)

        await #expect(throws: LemmyError.self) {
            try await client.uploadImage(Data([1]), filename: "image.jpg", mimeType: "image/jpeg")
        }
        await #expect(throws: LemmyError.self) {
            try await client.deleteImage(UploadedImage(url: URL(string: "https://\(host)/x")!, filename: "a/b", deleteToken: "t"))
        }
        #expect(FakeServer.requests(on: host).count == 1, "the bad delete never reaches the network")
    }

    @Test(arguments: [("abc.jpg", true), ("A-b_9.webp", true), ("..", false), ("a/b", false), ("a?b", false), ("", false), ("ç.jpg", false)])
    func safePathParts(_ text: String, _ safe: Bool) {
        #expect(UploadedImage.isSafePathPart(text) == safe)
    }

    @Test func tooLargeUploadExplainsItself() async throws {
        let host = "toolarge.v3.test"
        FakeServer.respond(on: host, status: 413, json: Data())
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)

        await #expect(throws: LemmyError.http(status: 413)) {
            try await client.uploadImage(Data([1]), filename: "image.jpg", mimeType: "image/jpeg")
        }
    }

    @Test func uploadsNeverGoToAnotherHost() async throws {
        let http = HTTPClient(apiBase: URL(string: "https://mine.test/api/v4")!, token: "secret", session: FakeServer.session)
        await #expect(throws: LemmyError.self) {
            let _: IgnoredResponse = try await http.upload(
                to: URL(string: "https://other.test/image")!, field: "images[]",
                filename: "a.jpg", mimeType: "image/jpeg", data: Data())
        }
        #expect(FakeServer.requests(on: "other.test").isEmpty)
    }

    @Test func v3CommunitySearch() async throws {
        let host = "search.v3.test"
        FakeServer.respond(on: host, json: Data(#"""
        {"type_":"Communities","comments":[],"posts":[],"users":[],"communities":[
          {"community":{"id":4,"name":"swift","title":"Swift","actor_id":"https://search.v3.test/c/swift"},
           "counts":{"subscribers":230},"subscribed":"NotSubscribed","blocked":false}
        ]}
        """#.utf8))
        let client = LemmyV3Client(host: host, session: FakeServer.session)

        let found = try await client.searchCommunities("swi ft", limit: 10)

        #expect(found.map(\.name) == ["swift"])
        #expect(found.first?.subscribers == 230)
        let request = try #require(FakeServer.requests(on: host).first)
        let items = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.contains(URLQueryItem(name: "q", value: "swi ft")))
        #expect(items.contains(URLQueryItem(name: "type_", value: "Communities")))
    }
}

// MARK: - Drafts and comments

@Suite("Drafts")
struct DraftTests {
    @Test(arguments: [
        ("example.org/page", "https://example.org/page"),
        ("https://example.org", "https://example.org"),
        ("http://example.org/a?b=c", "http://example.org/a?b=c"),
    ])
    func linksAreAccepted(_ typed: String, _ expected: String) {
        #expect(PostDraft.parseLink(typed)?.absoluteString == expected)
    }

    @Test(arguments: ["", "   ", "javascript:alert(1)", "file:///etc/passwd", "not a link", "localhost"])
    func badLinksAreRejected(_ typed: String) {
        #expect(PostDraft.parseLink(typed) == nil)
    }

    @Test func titleLimits() {
        #expect(PostDraft(communityID: 1, title: " a ").problem == .titleTooShort)
        #expect(PostDraft(communityID: 1, title: String(repeating: "x", count: 201)).problem == .titleTooLong)
        #expect(PostDraft(communityID: 1, title: "Fine").problem == nil)
        #expect(PostDraft(communityID: 1, title: "Fine", url: URL(string: "ftp://x.org")).problem == .badURL)
    }

    @Test func newReplyCountsInItsAncestors() {
        let person = Person(id: 1, name: "a")
        func comment(_ id: Int, _ path: [Int], children: Int = 0) -> OpenLemmyKit.Comment {
            OpenLemmyKit.Comment(id: id, postID: 1, content: "", path: path, published: .now, creator: person, childCount: children)
        }
        var collection = CommentCollection([comment(1, [1], children: 1), comment(2, [1, 2])])
        collection.insertNew(comment(3, [1, 2, 3]))

        #expect(collection[1]?.childCount == 2)
        #expect(collection[2]?.childCount == 1)
        let root = collection.tree[0]
        #expect(root.hiddenReplyCount == 0, "the new reply is not reported as missing")
        #expect(root.children[0].children.map(\.id) == [3])
    }
}

// MARK: - Image preparation

@Suite("Image preparation")
struct ImagePreparationTests {
    /// A JPEG with a GPS position and a camera model in its metadata.
    private func photoWithLocation(width: Int, height: Int, alpha: Bool = false) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: alpha ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.9, alpha: alpha ? 0.5 : 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())

        let data = NSMutableData()
        let type = alpha ? UTType.png : UTType.jpeg
        let destination = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        let metadata: [CFString: Any] = [
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 41.0082, kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 28.9784, kCGImagePropertyGPSLongitudeRef: "E",
            ],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "Secret Camera"],
        ]
        CGImageDestinationAddImage(destination, image, metadata as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func properties(_ data: Data) throws -> [CFString: Any] {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }

    @Test func locationAndCameraAreRemoved() throws {
        let original = try photoWithLocation(width: 400, height: 300)
        #expect(try properties(original)[kCGImagePropertyGPSDictionary] != nil, "the test photo has a location")

        let prepared = try ImagePreparation.prepare(original)
        let props = try properties(prepared.data)
        #expect(props[kCGImagePropertyGPSDictionary] == nil)
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        #expect(tiff?[kCGImagePropertyTIFFModel] == nil)
        #expect(prepared.mimeType == "image/jpeg")
    }

    @Test func largePhotosAreScaledDown() throws {
        let prepared = try ImagePreparation.prepare(try photoWithLocation(width: 4000, height: 3000))
        let props = try properties(prepared.data)
        #expect(props[kCGImagePropertyPixelWidth] as? Int == 2560)
        #expect(props[kCGImagePropertyPixelHeight] as? Int == 1920)
    }

    @Test func transparentImagesStayPNG() throws {
        let prepared = try ImagePreparation.prepare(try photoWithLocation(width: 50, height: 50, alpha: true))
        #expect(prepared.mimeType == "image/png")
        #expect(prepared.filename == "image.png")
        #expect(try properties(prepared.data)[kCGImagePropertyGPSDictionary] == nil)
    }

    @Test func garbageIsRejected() {
        #expect(throws: ImagePreparation.Failure.unreadable) {
            try ImagePreparation.prepare(Data("not an image".utf8))
        }
    }
}

@Suite("Editing")
struct EditingRequestTests {
    @Test func clearedFieldsAreSentEmptySoLemmyRemovesThem() async throws {
        let host = "edit-post.v3.test"
        FakeServer.respond(on: host, json: try wrapped("post_view", fixture: "v3_posts", list: "posts"))
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)

        _ = try await client.editPost(id: 4, PostDraft(communityID: 1, title: "New title"))

        let request = try #require(FakeServer.requests(on: host).first)
        #expect(request.method == "PUT")
        let body = try jsonBody(request)
        #expect(body["post_id"] as? Int == 4)
        #expect(body["url"] as? String == "")
        #expect(body["body"] as? String == "")
    }

    @Test func tagsAreSentOnlyWhenChosen() async throws {
        let host = "post-tags.v4.test"
        FakeServer.respond(on: host, json: try wrapped("post_view", fixture: "v4_posts", list: "items"))
        let client = LemmyV4Client(host: host, token: "t", session: FakeServer.session)
        func last() throws -> [String: Any] { try jsonBody(try #require(FakeServer.requests(on: host).last)) }

        _ = try await client.createPost(PostDraft(communityID: 1, title: "Hello", tagIDs: [3, 5]))
        #expect(try last()["tags"] as? [Int] == [3, 5])
        _ = try await client.createPost(PostDraft(communityID: 1, title: "Hello", tagIDs: []))
        #expect(try last()["tags"] == nil)

        // On an edit, leaving them out keeps the tags, and an empty list removes them.
        _ = try await client.editPost(id: 4, PostDraft(communityID: 1, title: "Hello"))
        #expect(try last()["tags"] == nil)
        _ = try await client.editPost(id: 4, PostDraft(communityID: 1, title: "Hello", tagIDs: []))
        #expect(try last()["tags"] as? [Int] == [])
    }
}

@Suite("Erasing")
struct ErasingTests {
    @Test func v3ErasePostOverwritesThenDeletes() async throws {
        let source = "erase-source.v3.test"
        FakeServer.respond(on: source, json: try wrapped("post_view", fixture: "v3_posts", list: "posts"))
        let post = try await LemmyV3Client(host: source, token: "t", session: FakeServer.session).post(id: 1)
        #expect(!post.isDeleted, "the fixture is a live post")

        let host = "erase-post.v3.test"
        FakeServer.respond(on: host, json: try wrapped("post_view", fixture: "v3_posts", list: "posts"))
        let client = LemmyV3Client(host: host, token: "t", session: FakeServer.session)
        _ = try await client.erasePost(post)

        let requests = FakeServer.requests(on: host)
        #expect(requests.map(\.method) == ["PUT", "POST"])
        let edit = try jsonBody(requests[0])
        #expect(edit["post_id"] as? Int == post.id)
        #expect(edit["name"] as? String == Erased.placeholder)
        #expect(edit["body"] as? String == "", "an empty string clears the text")
        #expect(edit["url"] as? String == "", "an empty string clears the link")
        #expect(requests[1].url.path() == "/api/v3/post/delete")
        #expect(try jsonBody(requests[1])["deleted"] as? Bool == true)
    }

    @Test func v3EraseCommentOverwritesTheText() async throws {
        let source = "erase-comment-source.v3.test"
        FakeServer.respond(on: source, json: try wrapped("comment_view", fixture: "v3_comments", list: "comments"))
        let comment = try await LemmyV3Client(host: source, token: "t", session: FakeServer.session)
            .editComment(id: 1, content: "x")

        let host = "erase-comment.v3.test"
        FakeServer.respond(on: host, json: try wrapped("comment_view", fixture: "v3_comments", list: "comments"))
        _ = try await LemmyV3Client(host: host, token: "t", session: FakeServer.session).eraseComment(comment)

        let requests = FakeServer.requests(on: host)
        let edit = try jsonBody(try #require(requests.first))
        #expect(edit["content"] as? String == Erased.placeholder)
        #expect(requests.last?.url.path() == "/api/v3/comment/delete")
    }

    @Test func erasedIsRecognised() {
        let community = Community(id: 1, name: "c", title: "c")
        let person = Person(id: 1, name: "p")
        var post = Post(id: 1, title: Erased.placeholder, published: .now, creator: person, community: community)
        #expect(post.isErased)
        post.body = "still here"
        #expect(!post.isErased)
    }
}
