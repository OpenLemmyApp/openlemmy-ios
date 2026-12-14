import Foundation

/// A link that looks like a Lemmy page: a post, comment, community, person or multi-community
/// on some instance. Such links open in the app instead of the browser.
///
/// Looking like one is not proof: `example.com/post/12` may be a blog. The app asks the
/// instance to resolve the link and falls back to the browser when that fails.
public enum LemmyLink: Hashable, Sendable {
    case post(host: String, id: Int)
    case comment(host: String, id: Int)
    /// `host` is the community's own instance.
    case community(name: String, host: String)
    case person(name: String, host: String)
    case multiCommunity(name: String, host: String)

    /// Sites that use `/u/` or `/c/` for something else.
    private static let notLemmy: [String] = ["reddit.com", "redd.it", "youtube.com", "github.com"]

    public static func parse(_ url: URL) -> LemmyLink? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host()?.lowercased(), host.contains("."),
              !notLemmy.contains(where: { host == $0 || host.hasSuffix(".\($0)") })
        else { return nil }
        let parts = url.path().split(separator: "/").map { $0.removingPercentEncoding ?? String($0) }
        guard parts.count >= 2 else { return nil }
        let kind = parts[0].lowercased()
        switch (kind, parts.count) {
        case ("post", 2):
            return Int(parts[1]).map { .post(host: host, id: $0) }
        case ("post", 4) where parts[2].lowercased() == "comment":
            // Older Lemmy pages linked comments as /post/1/comment/2.
            return Int(parts[3]).map { .comment(host: host, id: $0) }
        case ("comment", 2):
            return Int(parts[1]).map { .comment(host: host, id: $0) }
        case ("c", 2), ("u", 2), ("m", 2):
            guard let (name, home) = splitName(parts[1], defaultHost: host) else { return nil }
            switch kind {
            case "c": return .community(name: name, host: home)
            case "u": return .person(name: name, host: home)
            default: return .multiCommunity(name: name, host: home)
            }
        default:
            return nil
        }
    }

    /// `name` or `name@host`; Lemmy names are letters, digits and underscores.
    private static func splitName(_ raw: String, defaultHost: String) -> (String, String)? {
        let pieces = raw.split(separator: "@", omittingEmptySubsequences: false)
        guard let first = pieces.first, pieces.count <= 2 else { return nil }
        let name = String(first)
        guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) else { return nil }
        let home = pieces.count == 2 ? pieces[1].lowercased() : defaultHost
        guard home.contains("."), !home.contains("/") else { return nil }
        return (name, home)
    }

    public var host: String {
        switch self {
        case let .post(host, _), let .comment(host, _): host
        case let .community(_, host), let .person(_, host), let .multiCommunity(_, host): host
        }
    }

    /// What to hand to `resolve_object`: the page on the object's own instance. Instances
    /// tested in December 2026 (0.19 and 1.0) refused `!name@host` here but took links.
    public func resolveQuery(from url: URL) -> String {
        switch self {
        case let .community(name, host): "https://\(host)/c/\(name)"
        case let .person(name, host): "https://\(host)/u/\(name)"
        case let .multiCommunity(name, host): "https://\(host)/m/\(name)"
        case .post, .comment: url.absoluteString
        }
    }

    /// An address or Lemmy link in a search term, for looking it up directly:
    /// `!memes@lemmy.world`, `@name@lemmy.ml` or a page link.
    public static func lookupAddress(in term: String) -> String? {
        let text = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.contains(" ") else { return nil }
        if text.contains("://") {
            guard let url = URL(string: text), let link = parse(url) else { return nil }
            return link.resolveQuery(from: url)
        }
        // `!name@host` is a community, `@name@host` a person.
        guard let kind = ["!": "c", "@": "u"][text.first.map(String.init) ?? ""] else { return nil }
        let pieces = text.dropFirst().split(separator: "@", omittingEmptySubsequences: false)
        guard pieces.count == 2,
              let url = URL(string: "https://\(pieces[1])/\(kind)/\(pieces[0])"),
              let link = parse(url)
        else { return nil }
        return link.resolveQuery(from: url)
    }
}
