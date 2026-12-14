import Foundation

/// The comments this device erased, per account.
///
/// Lemmy never sends a deleted comment's text, not even to its author, so the app cannot
/// tell an erased comment from one that was only deleted. Remembering the ids it erased is
/// the only way to show that. Only numbers are kept, on this device, and they are dropped
/// when the account signs out. A comment erased from another app or device still looks
/// "only deleted" here; erasing it again does no harm.
enum ErasedComments {
    private static let key = "privacy.erasedComments"

    static func ids(for accountID: String?, in defaults: UserDefaults = .standard) -> Set<Int> {
        guard let accountID else { return [] }
        return Set(all(in: defaults)[accountID] ?? [])
    }

    static func insert(_ commentID: Int, for accountID: String?, in defaults: UserDefaults = .standard) {
        update(accountID, in: defaults) { $0.insert(commentID) }
    }

    static func remove(_ commentID: Int, for accountID: String?, in defaults: UserDefaults = .standard) {
        update(accountID, in: defaults) { $0.remove(commentID) }
    }

    static func forget(accountID: String, in defaults: UserDefaults = .standard) {
        var stored = all(in: defaults)
        stored[accountID] = nil
        defaults.set(stored, forKey: key)
    }

    private static func update(_ accountID: String?, in defaults: UserDefaults, _ change: (inout Set<Int>) -> Void) {
        guard let accountID else { return }
        var stored = all(in: defaults)
        var ids = Set(stored[accountID] ?? [])
        change(&ids)
        stored[accountID] = ids.isEmpty ? nil : ids.sorted()
        defaults.set(stored, forKey: key)
    }

    private static func all(in defaults: UserDefaults) -> [String: [Int]] {
        defaults.dictionary(forKey: key) as? [String: [Int]] ?? [:]
    }
}
