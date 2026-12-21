import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("RedGifs")
struct RedGifsTests {
    @Test func findsTheIdInPageLinks() {
        #expect(RedGifs.videoID(in: URL(string: "https://www.redgifs.com/watch/happybluewhale")!) == "happybluewhale")
        #expect(RedGifs.videoID(in: URL(string: "https://redgifs.com/watch/HappyBlueWhale?ref=x")!) == "happybluewhale")
        #expect(RedGifs.videoID(in: URL(string: "https://v3.redgifs.com/watch/abc123")!) == "abc123")
        #expect(RedGifs.videoID(in: URL(string: "https://www.redgifs.com/ifr/happybluewhale")!) == "happybluewhale")
    }

    @Test func leavesOtherLinksAlone() {
        for text in [
            "http://www.redgifs.com/watch/happybluewhale",       // not https
            "https://redgifs.com.example.org/watch/happybluewhale",
            "https://www.redgifs.com/users/someone",
            "https://www.redgifs.com/watch/happy-blue",           // not a plain id
            "https://www.redgifs.com/watch/a",
            "https://www.redgifs.com/watch/happybluewhale/extra",
            "https://imgur.com/watch/happybluewhale",
        ] {
            #expect(RedGifs.videoID(in: URL(string: text)!) == nil, "\(text)")
        }
    }

    @Test func fetchesOnlyRedGifsMediaFiles() {
        #expect(RedGifs.isMediaFile(URL(string: "https://media.redgifs.com/HappyBlueWhale.mp4")!))
        #expect(!RedGifs.isMediaFile(URL(string: "http://media.redgifs.com/HappyBlueWhale.mp4")!))
        #expect(!RedGifs.isMediaFile(URL(string: "https://media.redgifs.com.evil.example/a.mp4")!))
        #expect(!RedGifs.isMediaFile(URL(string: "https://example.org/a.mp4")!))
        #expect(!RedGifs.isMediaFile(URL(string: "https://media.redgifs.com/a.jpg")!))
    }

    @Test func asksForATokenThenTheVideo() async throws {
        let requests = RequestLog()
        let session = StubProtocol.session { request in
            requests.add(request)
            switch request.url?.path() {
            case "/v2/auth/temporary":
                #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
                return (200, #"{"token":"guest-token","addr":"x"}"#)
            case "/v2/gifs/happybluewhale":
                #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer guest-token")
                return (200, #"{"gif":{"id":"happybluewhale","urls":{"hd":"https://media.redgifs.com/HappyBlueWhale.mp4","sd":"https://media.redgifs.com/HappyBlueWhale-mobile.mp4"}}}"#)
            default:
                return (404, "{}")
            }
        }
        let redgifs = RedGifs(session: session)
        let file = try await redgifs.videoFile(id: "happybluewhale")
        #expect(file.absoluteString == "https://media.redgifs.com/HappyBlueWhale.mp4")
        // The second time comes from memory.
        _ = try await redgifs.videoFile(id: "happybluewhale")
        #expect(requests.paths == ["/v2/auth/temporary", "/v2/gifs/happybluewhale"])
    }

    @Test func refusesFilesOnOtherHosts() async {
        let session = StubProtocol.session { request in
            if request.url?.path() == "/v2/auth/temporary" { return (200, #"{"token":"t"}"#) }
            return (200, #"{"gif":{"urls":{"hd":"https://tracker.example/v.mp4","sd":null}}}"#)
        }
        await #expect(throws: RedGifs.Failure.unexpectedAnswer) {
            _ = try await RedGifs(session: session).videoFile(id: "happybluewhale")
        }
    }

    @Test func getsANewTokenOnceWhenTheOldOneIsRefused() async throws {
        let requests = RequestLog()
        let session = StubProtocol.session { request in
            requests.add(request)
            if request.url?.path() == "/v2/auth/temporary" {
                return (200, requests.paths.count == 1 ? #"{"token":"old"}"# : #"{"token":"new"}"#)
            }
            if request.value(forHTTPHeaderField: "Authorization") == "Bearer old" { return (401, "{}") }
            return (200, #"{"gif":{"urls":{"hd":null,"sd":"https://media.redgifs.com/A-mobile.mp4"}}}"#)
        }
        let file = try await RedGifs(session: session).videoFile(id: "happybluewhale")
        #expect(file.lastPathComponent == "A-mobile.mp4")
        #expect(requests.paths == ["/v2/auth/temporary", "/v2/gifs/happybluewhale", "/v2/auth/temporary", "/v2/gifs/happybluewhale"])
    }

    @Test func missingVideoIsNotFound() async {
        let session = StubProtocol.session { request in
            request.url?.path() == "/v2/auth/temporary" ? (200, #"{"token":"t"}"#) : (404, #"{"error":"gone"}"#)
        }
        await #expect(throws: RedGifs.Failure.notFound) {
            _ = try await RedGifs(session: session).videoFile(id: "happybluewhale")
        }
    }
}

final class RequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [URLRequest] = []
    func add(_ request: URLRequest) { lock.withLock { items.append(request) } }
    var paths: [String] { lock.withLock { items.compactMap { $0.url?.path() } } }
    var requests: [URLRequest] { lock.withLock { items } }
}

/// Answers each session's requests with its own handler, so tests can run in parallel.
final class StubProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) -> (Int, String)
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: Handler] = [:]
    private static let header = "X-Test-Stub"

    static func session(_ handler: @escaping Handler) -> URLSession {
        let id = UUID().uuidString
        lock.withLock { handlers[id] = handler }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        config.httpAdditionalHeaders = [header: id]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let id = request.value(forHTTPHeaderField: Self.header) ?? ""
        let handler = Self.lock.withLock { Self.handlers[id] }
        let (status, body) = handler?(request) ?? (500, "")
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// Talks to the real RedGifs API (read only, as a guest). Run with OPENLEMMY_REDGIFS_LIVE=1.
/// Where RedGifs is blocked (as in Turkey), add OPENLEMMY_TOR_LIVE=1 and run "Tor live",
/// which does the same check through Tor.
@Suite("RedGifs live", .enabled(if: ProcessInfo.processInfo.environment["OPENLEMMY_REDGIFS_LIVE"] == "1"
                                && ProcessInfo.processInfo.environment["OPENLEMMY_TOR_LIVE"] != "1"))
struct RedGifsLiveTests {
    static var wanted: Bool { ProcessInfo.processInfo.environment["OPENLEMMY_REDGIFS_LIVE"] == "1" }

    @Test func resolvesAVideoAndItsFileAnswers() async throws {
        try await Self.check(network: .direct)
    }

    static func check(network: NetworkConfiguration) async throws {
        let redgifs = RedGifs(network: network)
        // Any public video will do: take the id of the newest one.
        let session = network.makeThirdPartySession()
        struct Token: Decodable { let token: String }
        struct Search: Decodable { struct Gif: Decodable { let id: String }; let gifs: [Gif] }
        let (tokenData, _) = try await session.data(from: RedGifs.api.appending(path: "auth/temporary"))
        let token = try JSONDecoder().decode(Token.self, from: tokenData).token
        var request = URLRequest(url: RedGifs.api.appending(path: "gifs/search").appending(queryItems: [
            .init(name: "order", value: "latest"), .init(name: "count", value: "1"),
        ]))
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (searchData, searchResponse) = try await session.data(for: request)
        guard let search = try? JSONDecoder().decode(Search.self, from: searchData), let id = search.gifs.first?.id else {
            Issue.record("search answered \((searchResponse as? HTTPURLResponse)?.statusCode ?? 0): \(String(decoding: searchData.prefix(300), as: UTF8.self))")
            return
        }

        let page = try #require(URL(string: "https://www.redgifs.com/watch/\(id)"))
        #expect(RedGifs.videoID(in: page) == id.lowercased())
        let file = try await redgifs.videoFile(id: id.lowercased())
        #expect(RedGifs.isMediaFile(file))

        var head = URLRequest(url: file)
        head.httpMethod = "HEAD"
        let (_, response) = try await session.data(for: head)
        let http = try #require(response as? HTTPURLResponse)
        #expect(http.statusCode == 200)
        #expect(http.mimeType?.hasPrefix("video/") == true)
    }
}
