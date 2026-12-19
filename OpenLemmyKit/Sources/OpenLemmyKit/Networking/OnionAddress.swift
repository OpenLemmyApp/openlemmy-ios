import Foundation

/// Tor onion services (`….onion`), which some instances offer next to their normal address.
///
/// They are reached only through Tor: the address is the service's key, and the connection is
/// encrypted and authenticated end to end by Tor. So they are spoken to over plain `http://`,
/// as their own `Onion-Location` headers say, and never without Tor.
public enum OnionAddress {
    /// True for `name.onion` and `sub.name.onion` where `name` is a version 3 onion address
    /// (56 characters of base32). Older, shorter version 2 addresses no longer work in Tor.
    public static func isOnion(_ host: String) -> Bool {
        let labels = host.lowercased().split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, labels.last == "onion" else { return false }
        let key = labels[labels.count - 2]
        return key.count == 56 && key.allSatisfy { ("a"..."z").contains($0) || ("2"..."7").contains($0) }
    }

    /// Ends in `.onion` at all, valid or not: such names must never be looked up outside Tor.
    static func looksLikeOnion(_ host: String) -> Bool {
        host.lowercased().hasSuffix(".onion") || host.lowercased().hasSuffix(".onion.")
    }

    /// `http://host` for an onion service, `https://host` for everything else.
    public static func baseURL(host: String) -> URL? {
        URL(string: "\(isOnion(host) ? "http" : "https")://\(host)")
    }

    /// Whether a request may use this URL's scheme: HTTPS, or plain HTTP to an onion service.
    static func isSecureScheme(_ url: URL) -> Bool {
        switch url.scheme?.lowercased() {
        case "https": true
        case "http": url.host().map(isOnion) ?? false
        default: false
        }
    }
}

/// Added to every session that does not go through Tor: requests to an onion address fail at
/// once, so the name is never handed to the phone's DNS or sent anywhere else.
final class OnionGuardURLProtocol: URLProtocol {
    static let message = String(localized: "Onion addresses only work with Tor on (Settings → Tor).")

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host().map(OnionAddress.looksLikeOnion) ?? false
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotFindHost,
                            userInfo: [NSLocalizedDescriptionKey: Self.message])
        client?.urlProtocol(self, didFailWithError: error)
    }

    override func stopLoading() {}
}
