import Foundation
import OpenLemmyKit

/// The app's NSFW choices for one account, kept on this device only.
struct NSFWPrefs: Codable, Equatable {
    /// Which NSFW posts All and Local show when the account shows NSFW at all.
    var feedMode: NSFWFeedMode = .joinedOnly
    /// Media in communities you joined starts unblurred.
    var clearInJoined = false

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
