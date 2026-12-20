import Foundation

/// Removes tracking parameters (utm_source, fbclid and the like) from a link. They tell the
/// site where the click came from and who shared it; the page is the same without them.
public enum TrackingParameters {
    /// Removed on every site.
    static let everywhere: Set<String> = [
        "fbclid", "gclid", "gclsrc", "dclid", "gbraid", "wbraid", "msclkid", "yclid", "twclid",
        "ttclid", "li_fat_id", "mc_cid", "mc_eid", "igshid", "_hsenc", "_hsmi", "__hssc", "__hstc",
        "__hsfp", "hsctatracking", "mkt_tok", "oly_anon_id", "oly_enc_id", "vero_id", "rb_clickid",
        "s_cid", "_ga", "_gl", "srsltid", "ref_src", "ref_url",
    ]
    /// Removed on every site when the name starts with one of these.
    static let prefixes = ["utm_"]
    /// Removed only on these sites, where the name is a share or tracking id.
    static let bySite: [String: Set<String>] = [
        "youtube.com": ["si", "pp"],
        "youtu.be": ["si"],
        "spotify.com": ["si"],
        "instagram.com": ["igsh"],
        "twitter.com": ["s", "t"],
        "x.com": ["s", "t"],
        "reddit.com": ["share_id", "rdt"],
        "tiktok.com": ["_r", "_t", "is_from_webapp", "sender_device"],
    ]

    /// The link without tracking parameters. Anything else, the fragment included, stays.
    public static func removed(from url: URL) -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = parts.queryItems, !items.isEmpty else { return url }
        let host = (parts.host ?? "").lowercased()
        let siteNames = bySite.first { host == $0.key || host.hasSuffix("." + $0.key) }?.value ?? []
        let kept = items.filter { item in
            let name = item.name.lowercased()
            return !everywhere.contains(name)
                && !prefixes.contains { name.hasPrefix($0) }
                && !siteNames.contains(name)
        }
        guard kept.count != items.count else { return url }
        parts.queryItems = kept.isEmpty ? nil : kept
        return parts.url ?? url
    }
}
