import Foundation

/// The file Lemmy makes of an account: profile, settings, and the addresses of followed
/// communities, saved posts and comments, and everything blocked. It holds no password, and
/// the email address Lemmy puts in is taken out, since restoring never uses it.
public struct SettingsBackup: Sendable, Hashable {
    /// What can be restored separately.
    public enum Part: String, CaseIterable, Sendable, Hashable {
        /// Display name, bio, Matrix address and the bot mark. Lemmy doesn't restore pictures.
        case profile
        case settings
        case communities
        case saved
        case blocks
    }

    public enum Problem: Error, Equatable, Sendable {
        case notABackup
        /// Lemmy takes at most 10,000 addresses, but only checks after changing the profile.
        case tooManyItems
    }

    static let itemLimit = 10_000

    private let fields: [String: JSONValue]

    /// Reads a file. Throws `Problem.notABackup` for anything Lemmy did not make.
    public init(file data: Data) throws {
        guard let value = try? JSONDecoder().decode(JSONValue.self, from: data), let fields = value.object,
              fields["followed_communities"]?.array != nil || fields["settings"]?.object != nil else {
            throw Problem.notABackup
        }
        self.init(fields)
    }

    init(_ fields: [String: JSONValue]) {
        var fields = fields
        if var settings = fields["settings"]?.object {
            settings["email"] = nil
            fields["settings"] = .object(settings)
        }
        self.fields = fields
    }

    public func fileData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(fields)
    }

    // MARK: What is inside

    public var displayName: String? { fields["display_name"]?.string?.nilIfBlank }
    public var communityCount: Int { addresses("followed_communities").count }
    public var savedPostCount: Int { addresses("saved_posts").count }
    public var savedCommentCount: Int { addresses("saved_comments").count }
    public var blockedCommunityCount: Int { addresses("blocked_communities").count }
    public var blockedPersonCount: Int { addresses("blocked_users").count }
    public var blockedInstanceCount: Int { Set(instances + instancesPeople).count }

    /// The parts this file has something for.
    public var parts: Set<Part> {
        var parts: Set<Part> = []
        if [displayName, text("bio"), text("matrix_id")].contains(where: { $0 != nil }) { parts.insert(.profile) }
        if fields["settings"]?.object != nil { parts.insert(.settings) }
        if communityCount > 0 { parts.insert(.communities) }
        if savedPostCount + savedCommentCount > 0 { parts.insert(.saved) }
        if blockedCommunityCount + blockedPersonCount + blockedInstanceCount + keywords.count > 0 { parts.insert(.blocks) }
        return parts
    }

    private func text(_ key: String) -> String? { fields[key]?.string?.nilIfBlank }

    /// One bad address makes the instance refuse the whole file, so those are left out.
    private func addresses(_ key: String) -> [String] {
        (fields[key]?.array ?? []).compactMap(\.string).filter {
            guard let url = URL(string: $0) else { return false }
            return SafeLinks.isWebURL(url)
        }
    }

    private func texts(_ key: String) -> [String] {
        (fields[key]?.array ?? []).compactMap { $0.string?.nilIfBlank }
    }

    private var instances: [String] { texts("blocked_instances") + texts("blocked_instances_communities") }
    private var instancesPeople: [String] { texts("blocked_instances_persons") }
    private var keywords: [String] { texts("blocking_keywords") }

    private var version: APIVersion {
        let isV4 = fields["blocked_instances_communities"] != nil
            || fields["settings"]?.object?["default_post_sort_type"] != nil
        return isV4 ? .v4 : .v3
    }

    // MARK: Restoring

    /// The settings Lemmy takes over from a file. It ignores the rest.
    private static let restorable: Set<String> = [
        "show_nsfw", "theme", "default_sort_type", "default_post_sort_type", "default_comment_sort_type",
        "default_listing_type", "interface_language", "show_avatars", "show_media", "hide_posts_with_media",
        "send_notifications_to_email", "show_scores", "show_score", "show_upvotes", "show_downvotes",
        "show_upvote_percentage", "show_bot_accounts", "show_read_posts", "open_links_in_new_tab", "blur_nsfw",
        "auto_expand", "infinite_scroll_enabled", "post_listing_mode",
        "score", "upvotes", "downvotes", "upvote_percentage",
    ]

    /// What to send so that only `parts` change.
    ///
    /// `account` is `my_user` as the target instance sends it. It is needed because Lemmy 0.19
    /// clears a name, bio or Matrix address that is missing, and refuses the whole file when
    /// the settings were made by a version with other fields. So the file's values are laid
    /// over settings the instance wrote itself. A refused try still uses up the day's allowance.
    func request(restoring parts: Set<Part>, account: JSONValue, on target: APIVersion) throws -> JSONValue {
        let account = account.object ?? [:]
        let user = account["local_user_view"]?.object
        guard let person = user?["person"]?.object else { throw LemmyError.notLoggedIn }

        var body: [String: JSONValue] = [:]
        for (key, current) in [("display_name", "display_name"), ("bio", "bio"), ("matrix_id", "matrix_user_id")] {
            let mine = parts.contains(.profile) ? text(key) : nil
            if let value = mine ?? person[current]?.string { body[key] = .string(value) }
        }
        if parts.contains(.profile), case let .bool(bot)? = fields["bot_account"] { body["bot_account"] = .bool(bot) }

        if parts.contains(.settings) {
            if let current = user?["local_user"]?.object {
                body["settings"] = overlay("settings", on: current, target: target)
            }
            if target == .v3, let current = user?["local_user_vote_display_mode"]?.object {
                body["vote_display_mode_settings"] = overlay("vote_display_mode_settings", on: current, target: target)
            }
            if target == .v4 { body["discussion_languages"] = Self.list(texts("discussion_languages")) }
        }

        var count = 0
        func add(_ key: String, _ values: [String]) {
            var seen: Set<String> = []
            let unique = values.filter { seen.insert($0).inserted }
            count += unique.count
            body[key] = Self.list(unique)
        }
        if parts.contains(.communities) { add("followed_communities", addresses("followed_communities")) }
        if parts.contains(.saved) {
            add("saved_posts", addresses("saved_posts"))
            add("saved_comments", addresses("saved_comments"))
        }
        if parts.contains(.blocks) {
            add("blocked_communities", addresses("blocked_communities"))
            add("blocked_users", addresses("blocked_users"))
            switch target {
            case .v3:
                add("blocked_instances", instances)
            case .v4:
                add("blocked_instances_communities", instances)
                add("blocked_instances_persons", instancesPeople)
                // These replace what is there, so the current ones go along.
                let current = (account["keyword_blocks"]?.array ?? []).compactMap(\.string)
                if !keywords.isEmpty {
                    let known = Set(current)
                    body["blocking_keywords"] = Self.list(current + keywords.filter { !known.contains($0) })
                }
            }
        }
        guard count <= Self.itemLimit else { throw Problem.tooManyItems }
        return .object(body)
    }

    private static func list(_ values: [String]) -> JSONValue { .array(values.map(JSONValue.string)) }

    /// Only values of the same kind are taken over. Words such as sort orders are spelled
    /// differently in the two API versions, so those only move between equal ones.
    private func overlay(_ key: String, on current: [String: JSONValue], target: APIVersion) -> JSONValue {
        var result = current
        for (name, value) in fields[key]?.object ?? [:] where Self.restorable.contains(name) {
            // A file can turn NSFW off, never on: that is done on the instance's website only.
            if name == "show_nsfw", value == .bool(true) { continue }
            switch (value, current[name]) {
            case (.bool, .bool?): result[name] = value
            case (.string, .string?) where version == target: result[name] = value
            default: break
            }
        }
        return .object(result)
    }
}

extension SettingsBackup.Problem: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notABackup:
            String(localized: "This is not a Lemmy settings backup.")
        case .tooManyItems:
            String(localized: "Lemmy restores at most 10,000 items at a time. Leave out a part, such as saved posts.")
        }
    }
}

extension LemmyError {
    /// Saving and restoring have their own limit, usually one of either per day.
    static func explainingBackupLimit<T>(_ work: () async throws -> T) async throws -> T {
        do {
            return try await work()
        } catch LemmyError.server(code: "rate_limit_error", _, let status) {
            throw LemmyError.server(code: "settings_backup_limit", message: nil, status: status)
        } catch LemmyError.server(_, _, status: 429), LemmyError.http(status: 429) {
            throw LemmyError.server(code: "settings_backup_limit", message: nil, status: 429)
        } catch LemmyError.http(status: 404) {
            throw LemmyError.unsupported
        }
    }
}
