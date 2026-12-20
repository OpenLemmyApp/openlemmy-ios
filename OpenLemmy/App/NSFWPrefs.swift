import Foundation
import OpenLemmyKit

/// The app's NSFW choices for one account, kept on this device only. Showing NSFW at all,
/// and blurring at all, are the account's own settings on the instance.
struct NSFWPrefs: Codable, Equatable {
    /// Whether All, Local and Subscribed show NSFW posts.
    var showOnFrontPage = true
    var frontPageScope = NSFWFeedScope.all
    /// When the account blurs: only in lists, not on pages opened on purpose.
    var blurOnlyInLists = false

    init() {}

    private enum CodingKeys: String, CodingKey {
        case showOnFrontPage, frontPageScope, blurOnlyInLists
        case feedMode // Before 2026-12-21: "hide", "joinedOnly" or "show".
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let old = try c.decodeIfPresent(String.self, forKey: .feedMode) {
            showOnFrontPage = old != "hide"
            frontPageScope = old == "joinedOnly" ? .joined : .all
        }
        showOnFrontPage = try c.decodeIfPresent(Bool.self, forKey: .showOnFrontPage) ?? showOnFrontPage
        frontPageScope = try c.decodeIfPresent(NSFWFeedScope.self, forKey: .frontPageScope) ?? frontPageScope
        blurOnlyInLists = try c.decodeIfPresent(Bool.self, forKey: .blurOnlyInLists) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(showOnFrontPage, forKey: .showOnFrontPage)
        try c.encode(frontPageScope, forKey: .frontPageScope)
        try c.encode(blurOnlyInLists, forKey: .blurOnlyInLists)
    }

    private static let key = "nsfw.prefsByAccount"

    static func load(from defaults: UserDefaults) -> [String: NSFWPrefs] {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([String: NSFWPrefs].self, from: data) else { return [:] }
        return decoded
    }

    static func save(_ all: [String: NSFWPrefs], to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(all) { defaults.set(data, forKey: key) }
    }
}
