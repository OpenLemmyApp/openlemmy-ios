import Foundation

/// Finds the video file behind a redgifs.com link, so it can play inside the post.
///
/// RedGifs hands out its files only through its API: first a short-lived guest token from
/// api.redgifs.com, then the video's details, which name a file on media.redgifs.com. That
/// means the app talks to RedGifs for the user, so it only happens when the user turned it on
/// (off by default; App settings say which sites are contacted). Requests take the app's
/// network setting, Tor included, keep no cookies, and the token stays in memory only.
public final class RedGifs: @unchecked Sendable {
    public enum Failure: Error, Equatable {
        case notFound
        case http(Int)
        case unexpectedAnswer
    }

    nonisolated(unsafe) public private(set) static var shared = RedGifs(network: .direct)

    public static func configure(_ network: NetworkConfiguration) {
        shared.invalidate()
        shared = RedGifs(network: network)
    }

    static let api = URL(string: "https://api.redgifs.com/v2/")!

    private let session: URLSession
    private let lock = NSLock()
    private var token: (value: String, expires: Date)?
    private var found: [String: URL] = [:]

    public convenience init(network: NetworkConfiguration) {
        self.init(session: network.makeThirdPartySession())
    }

    init(session: URLSession) {
        self.session = session
    }

    /// Cancels requests in flight and forgets the token; used when the app switches network.
    public func invalidate() {
        session.invalidateAndCancel()
        lock.withLock {
            token = nil
            found = [:]
        }
    }

    /// The video's id when the link is a RedGifs page (`redgifs.com/watch/<id>`, or the
    /// embed form `/ifr/<id>`); `nil` for anything else.
    public static func videoID(in url: URL) -> String? {
        guard url.scheme?.lowercased() == "https", let host = url.host()?.lowercased(),
              ["redgifs.com", "www.redgifs.com", "v3.redgifs.com"].contains(host) else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count == 2, ["watch", "ifr"].contains(parts[0].lowercased()) else { return nil }
        let id = parts[1].lowercased()
        // Ids are a few words run together; anything else is not looked up.
        guard (3...64).contains(id.count), id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else {
            return nil
        }
        return id
    }

    /// The address of the video file, on media.redgifs.com.
    public func videoFile(id: String) async throws -> URL {
        if let known = lock.withLock({ found[id] }) { return known }
        do {
            let file = try await lookUp(id: id, token: currentToken())
            lock.withLock { found[id] = file }
            return file
        } catch Failure.http(401) {
            // The guest token ran out early: get a new one once.
            lock.withLock { token = nil }
            let file = try await lookUp(id: id, token: currentToken())
            lock.withLock { found[id] = file }
            return file
        }
    }

    private func currentToken() async throws -> String {
        if let token = lock.withLock({ token }), token.expires > .now { return token.value }
        struct Answer: Decodable { let token: String }
        let answer: Answer = try await get(Self.api.appending(path: "auth/temporary"), token: nil)
        guard !answer.token.isEmpty else { throw Failure.unexpectedAnswer }
        // Guest tokens last about a day; ask again well before that.
        lock.withLock { token = (answer.token, Date.now.addingTimeInterval(12 * 3600)) }
        return answer.token
    }

    private func lookUp(id: String, token: String) async throws -> URL {
        struct Answer: Decodable {
            struct Gif: Decodable {
                struct URLs: Decodable { let hd: String?; let sd: String? }
                let urls: URLs
            }
            let gif: Gif
        }
        let answer: Answer = try await get(Self.api.appending(path: "gifs").appending(path: id), token: token)
        for candidate in [answer.gif.urls.hd, answer.gif.urls.sd] {
            if let text = candidate, let url = URL(string: text), Self.isMediaFile(url) { return url }
        }
        throw Failure.unexpectedAnswer
    }

    /// Only files on RedGifs' own media host are fetched, whatever the answer says.
    static func isMediaFile(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host()?.lowercased() else { return false }
        return (host == "media.redgifs.com" || host.hasSuffix(".redgifs.com"))
            && ["mp4", "m4v"].contains(url.pathExtension.lowercased())
    }

    private func get<Answer: Decodable>(_ url: URL, token: String?) async throws -> Answer {
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        // The token must not follow a redirect to another host.
        let (data, response) = try await session.data(for: request, delegate: RedirectGuard.shared)
        guard let http = response as? HTTPURLResponse else { throw Failure.unexpectedAnswer }
        switch http.statusCode {
        case 200..<300: break
        case 404, 410: throw Failure.notFound
        default: throw Failure.http(http.statusCode)
        }
        do {
            return try JSONDecoder().decode(Answer.self, from: data)
        } catch {
            throw Failure.unexpectedAnswer
        }
    }
}
