import Foundation

/// How the app reaches the network.
///
/// Every request in the app goes through a session made here, so a later privacy mode
/// (Tor through a local SOCKS proxy, for example) only has to change this one place.
public struct NetworkConfiguration: Sendable, Hashable {
    /// A local SOCKS5 proxy, such as an embedded Tor client.
    public var socksProxy: SOCKSProxy?
    public var timeout: TimeInterval

    public struct SOCKSProxy: Sendable, Hashable {
        public var host: String
        public var port: Int
        public init(host: String = "127.0.0.1", port: Int) {
            self.host = host
            self.port = port
        }
    }

    public init(socksProxy: SOCKSProxy? = nil, timeout: TimeInterval = 30) {
        self.socksProxy = socksProxy
        self.timeout = timeout
    }

    public static let direct = NetworkConfiguration()

    public func makeSession() -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = timeout
        config.httpAdditionalHeaders = ["User-Agent": Self.userAgent]
        // No HTTP cache for API calls. Instances mark responses such as /site as public for a
        // minute without varying on the login token, so a cached guest response would be served
        // right after signing in, and one account's data could show up in another.
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        applyProxy(to: config)
        return URLSession(configuration: config)
    }

    /// Every session the app makes goes through here.
    func applyProxy(to config: URLSessionConfiguration) {
        if let socksProxy {
            config.connectionProxyDictionary = [
                "SOCKSEnable": 1,
                "SOCKSProxy": socksProxy.host,
                "SOCKSPort": socksProxy.port,
            ]
        }
    }

    /// Identifies the app to instance admins without saying anything about the user.
    public static let userAgent = "OpenLemmy/0.1 (iOS)"
}

/// A small JSON-over-HTTPS client bound to one instance and, optionally, one login token.
public struct HTTPClient: Sendable {
    public enum Method: String, Sendable {
        case get = "GET", post = "POST", put = "PUT", delete = "DELETE"
    }

    /// `https://host/api/v3` or `https://host/api/v4`.
    public let apiBase: URL
    public let token: String?
    private let session: URLSession

    public init(apiBase: URL, token: String?, session: URLSession) {
        self.apiBase = apiBase
        self.token = token
        self.session = session
    }

    func get<Response: Decodable>(
        _ path: String,
        query: [URLQueryItem] = [],
        as type: Response.Type = Response.self
    ) async throws -> Response {
        let request = try makeRequest(.get, path, query: query, body: nil)
        return try await perform(request)
    }

    func send<Response: Decodable>(
        _ method: Method,
        _ path: String,
        body: some Encodable,
        as type: Response.Type = Response.self
    ) async throws -> Response {
        let data: Data
        do {
            data = try LemmyJSON.encoder.encode(body)
        } catch {
            throw LemmyError.decoding("Could not encode request: \(error)")
        }
        let request = try makeRequest(method, path, query: [], body: data)
        return try await perform(request)
    }

    /// Sends a file as `multipart/form-data`, the way Lemmy's image endpoints expect it.
    /// The URL must be on this client's own host, since the login token goes with it.
    func upload<Response: Decodable>(
        to url: URL,
        field: String,
        filename: String,
        mimeType: String,
        data: Data,
        as type: Response.Type = Response.self
    ) async throws -> Response {
        guard url.scheme?.lowercased() == "https",
              url.host()?.lowercased() == apiBase.host()?.lowercased() else {
            throw LemmyError.invalidInstance(url.host() ?? url.absoluteString)
        }
        let boundary = "OpenLemmy-\(UUID().uuidString)"
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"\(field)\"; filename=\"\(filename)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var request = URLRequest(url: url)
        request.httpMethod = Method.post.rawValue
        request.httpBody = body
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return try await perform(request)
    }

    /// A request whose answer has no body worth reading (pict-rs answers deletes with 204).
    /// Same rule as uploads: only to this client's own host.
    func callWithoutBody(_ method: Method, url: URL) async throws {
        guard url.scheme?.lowercased() == "https",
              url.host()?.lowercased() == apiBase.host()?.lowercased() else {
            throw LemmyError.invalidInstance(url.host() ?? url.absoluteString)
        }
        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let response: URLResponse
        do {
            (_, response) = try await session.data(for: request, delegate: RedirectGuard.shared)
        } catch {
            throw LemmyError.transport(error.localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw LemmyError.http(status: status) }
    }

    private func makeRequest(
        _ method: Method,
        _ path: String,
        query: [URLQueryItem],
        body: Data?
    ) throws -> URLRequest {
        var url = apiBase.appending(path: path)
        if !query.isEmpty {
            url.append(queryItems: query)
        }
        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func perform<Response: Decodable>(_ request: URLRequest) async throws -> Response {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request, delegate: RedirectGuard.shared)
        } catch let error as URLError {
            throw LemmyError.transport(error.localizedDescription)
        } catch {
            throw LemmyError.transport(error.localizedDescription)
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            if let body = try? LemmyJSON.decoder.decode(LemmyErrorBody.self, from: data) {
                throw LemmyError.server(code: body.error, message: body.message, status: status)
            }
            throw LemmyError.http(status: status)
        }

        do {
            return try LemmyJSON.decoder.decode(Response.self, from: data)
        } catch {
            throw LemmyError.decoding(String(describing: error))
        }
    }
}

extension Array where Element == URLQueryItem {
    /// Appends an item only when the value is present.
    mutating func add(_ name: String, _ value: (some CustomStringConvertible)?) {
        if let value { append(URLQueryItem(name: name, value: value.description)) }
    }
}
