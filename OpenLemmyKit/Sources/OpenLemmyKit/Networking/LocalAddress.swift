import Foundation
import Network

/// Addresses on the phone itself or on the network it is attached to (a home router,
/// a printer), written as numbers or as `.local` names.
///
/// Pictures and videos in posts come from strangers. Without this check a post could make
/// the app send requests into the reader's home network, or bring up iOS's "find devices on
/// your local network" question. A Lemmy instance never serves its media from such an
/// address, so these are refused. (Names that only later turn out to point at a local address
/// are not caught here; with Tor on, Tor refuses them all.)
public enum LocalAddress {
    public static func isLocal(_ url: URL) -> Bool {
        guard let host = url.host(percentEncoded: false) else { return false }
        return isLocal(host: host)
    }

    public static func isLocal(host rawHost: String) -> Bool {
        var host = rawHost.lowercased()
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        if host.hasSuffix(".") { host = String(host.dropLast()) }
        if host.isEmpty || host == "localhost" || host.hasSuffix(".local") { return true }
        if let v6 = IPv6Address(host) { return isLocal(v6) }
        if let v4 = numericIPv4(host) { return isLocal(v4) }
        return false
    }

    /// Also takes the short and odd forms the system accepts, such as `127.1`,
    /// `2130706433` or `0x7f.0.0.1`, which all mean 127.0.0.1.
    private static func numericIPv4(_ host: String) -> [UInt8]? {
        let allowed = Set("0123456789abcdefx.")
        guard host.allSatisfy(allowed.contains), host.first?.isNumber == true else { return nil }
        var address = in_addr()
        guard inet_aton(host, &address) == 1 else { return nil }
        let value = UInt32(bigEndian: address.s_addr)
        return [UInt8(value >> 24), UInt8(value >> 16 & 0xff), UInt8(value >> 8 & 0xff), UInt8(value & 0xff)]
    }

    private static func isLocal(_ b: [UInt8]) -> Bool {
        switch b[0] {
        case 0, 10, 127: true                       // "this network", private, loopback
        case 100: (64...127).contains(b[1])          // carrier-grade NAT
        case 169: b[1] == 254                        // link-local
        case 172: (16...31).contains(b[1])           // private
        case 192: b[1] == 168 || (b[1] == 0 && b[2] == 0) // private, protocol assignments
        case 198: b[1] == 18 || b[1] == 19           // benchmarking
        case 224...255: true                         // multicast, reserved, broadcast
        default: false
        }
    }

    private static func isLocal(_ address: IPv6Address) -> Bool {
        let b = [UInt8](address.rawValue)
        if b[0..<15].allSatisfy({ $0 == 0 }) { return true }      // :: and ::1
        if b[0] & 0xfe == 0xfc { return true }                    // unique local fc00::/7
        if b[0] == 0xfe, b[1] & 0xc0 == 0x80 { return true }      // link-local fe80::/10
        if b[0] == 0xff { return true }                           // multicast
        // An IPv4 address written as IPv6 (::ffff:a.b.c.d or ::a.b.c.d).
        if b[0..<10].allSatisfy({ $0 == 0 }), (b[10] == 0xff && b[11] == 0xff) || (b[10] == 0 && b[11] == 0) {
            return isLocal(Array(b[12..<16]))
        }
        return false
    }
}

/// Refuses redirects to a local address, for sessions that fetch media from strangers.
final class MediaRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    static let shared = MediaRedirectGuard()

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        guard let url = request.url, !LocalAddress.isLocal(url) else { return nil }
        return request
    }
}
