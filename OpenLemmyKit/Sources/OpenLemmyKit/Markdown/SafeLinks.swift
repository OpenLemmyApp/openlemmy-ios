import Foundation

/// Decides which links from posts and comments the app is willing to open.
///
/// Content comes from strangers, so links are limited to the web and email. Other
/// schemes (`tel:`, `sms:`, other apps' deep links, `file:`, `javascript:`) are dropped
/// so a post cannot start a call or drive another app with one tap.
public enum SafeLinks {
    public static let allowedSchemes: Set<String> = ["http", "https", "mailto"]

    public static func isAllowed(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return allowedSchemes.contains(scheme)
    }

    public static func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    /// Lemmy writes links to its own pages as `/c/name@host` or `/u/name`.
    /// They are resolved against the instance the user is browsing.
    public static func resolve(_ url: URL, relativeTo host: String?) -> URL? {
        if url.scheme != nil { return isAllowed(url) ? url : nil }
        guard let host, url.relativeString.hasPrefix("/") else { return nil }
        guard let base = OnionAddress.baseURL(host: host) else { return nil }
        return URL(string: base.absoluteString + url.relativeString)
    }
}
