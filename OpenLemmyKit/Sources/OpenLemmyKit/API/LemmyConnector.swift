import Foundation

/// Finds out which API an instance speaks and hands back the right client.
public struct LemmyConnector: Sendable {
    public let network: NetworkConfiguration
    private let session: URLSession

    public init(network: NetworkConfiguration = .direct) {
        self.network = network
        self.session = network.makeSession()
    }

    /// Cancels everything in flight on this connector's session. Called when the app switches
    /// network (Tor on or off), so no old connection stays open.
    public func invalidate() {
        session.invalidateAndCancel()
    }

    /// What check.torproject.org says about where requests come from.
    public struct TorCheck: Decodable, Sendable, Equatable {
        public let isTor: Bool
        public let ip: String
        enum CodingKeys: String, CodingKey { case isTor = "IsTor", ip = "IP" }
    }

    /// Asks the Tor Project whether this connector's requests arrive through Tor. Only on the
    /// user's request (it contacts a site other than the instance).
    public func checkTor() async throws -> TorCheck {
        var request = URLRequest(url: URL(string: "https://check.torproject.org/api/ip")!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw LemmyError.transport(error.localizedDescription)
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw LemmyError.http(status: (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        do {
            return try JSONDecoder().decode(TorCheck.self, from: data)
        } catch {
            throw LemmyError.decoding("check.torproject.org: \(error)")
        }
    }

    /// Cleans up what a user types: `https://Lemmy.World/c/memes` → `lemmy.world`.
    public static func normalizeHost(_ input: String) throws -> String {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let at = text.lastIndex(of: "@"), !text.contains("/") {
            text = String(text[text.index(after: at)...])
        }
        if !text.contains("://") { text = "https://" + text }
        guard let host = URL(string: text)?.host(), host.contains("."),
              !host.hasPrefix("."), !host.hasSuffix(".") else {
            throw LemmyError.invalidInstance(input)
        }
        // A mistyped onion address would otherwise be looked up as an ordinary name.
        if OnionAddress.looksLikeOnion(host), !OnionAddress.isOnion(host) {
            throw LemmyError.invalidInstance(input)
        }
        return host
    }

    /// Lemmy 1.0 and later get the v4 client; older servers get v3.
    static func apiVersion(forServerVersion version: String) -> APIVersion {
        let digits = version.drop { !$0.isNumber }
        let major = Int(digits.prefix { $0.isNumber }) ?? 0
        return major >= 1 ? .v4 : .v3
    }

    /// Builds a client without a network round trip, for an instance whose version is known.
    public func client(host: String, apiVersion: APIVersion, token: String? = nil) -> any LemmyClient {
        switch apiVersion {
        case .v3: LemmyV3Client(host: host, token: token, session: session)
        case .v4: LemmyV4Client(host: host, token: token, session: session)
        }
    }

    /// Asks the instance for its version, then returns a matching client and the site info.
    public func connect(to rawHost: String, token: String? = nil) async throws -> (client: any LemmyClient, info: InstanceInfo) {
        let host = try Self.normalizeHost(rawHost)
        let version = try await detectVersion(host: host)
        let client = client(host: host, apiVersion: Self.apiVersion(forServerVersion: version), token: token)
        let info = try await client.instanceInfo()
        return (client, info)
    }

    private struct VersionOnly: Decodable { let version: String }

    private func detectVersion(host: String) async throws -> String {
        // Lemmy 1.0 still answers on /api/v3, so v3 works as the probe for both.
        for path in ["api/v3/site", "api/v4/site"] {
            guard let base = OnionAddress.baseURL(host: host) else { throw LemmyError.invalidInstance(host) }
            let http = HTTPClient(apiBase: base, token: nil, session: session)
            do {
                let site: VersionOnly = try await http.get(path)
                return site.version
            } catch LemmyError.http(status: 404), LemmyError.server(code: _, message: _, status: 404) {
                continue
            } catch let LemmyError.decoding(detail) {
                throw LemmyError.decoding("\(host) does not look like a Lemmy instance (\(detail))")
            }
        }
        throw LemmyError.invalidInstance(host)
    }
}
