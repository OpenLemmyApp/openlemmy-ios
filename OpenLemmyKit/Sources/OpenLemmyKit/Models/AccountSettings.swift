import Foundation

/// A language posts and comments can be written in.
public struct Language: Identifiable, Hashable, Sendable {
    /// Lemmy's own number for the language. 0 is "Undetermined".
    public var id: Int
    /// ISO 639 code, such as `en`; `und` for undetermined.
    public var code: String
    /// The language's name in that language, as the instance gives it.
    public var name: String

    public static let undeterminedID = 0

    public init(id: Int, code: String, name: String) {
        self.id = id
        self.code = code
        self.name = name
    }
}

/// The signed-in user's settings that live on the instance, so they apply on the web and
/// in other apps too. Only what the app shows or what changes what the server sends.
public struct AccountSettings: Hashable, Sendable {
    public var showNSFW: Bool
    public var blurNSFW: Bool
    public var showBotAccounts: Bool
    /// Marks your own account as a bot.
    public var isBotAccount: Bool
    /// The feed the web interface opens on. `nil` when the instance sent a kind the app
    /// does not know (such as moderator view); it is then left as it is.
    public var defaultListing: ListingType?
    public var defaultSort: PostSort?
    /// The address on the account, empty for none.
    public var email: String
    public var emailVerified: Bool
    public var sendNotificationsToEmail: Bool
    /// The languages you want to see. Posts in other languages are left out of feeds.
    public var discussionLanguages: [Int]
    /// Read only here: two-factor sign-in is turned on elsewhere.
    public var twoFactorEnabled: Bool

    // Lemmy 1.0 and later; `nil` on 0.19.

    public var defaultCommentSort: CommentSort?
    /// Lets other people send you private messages.
    public var privateMessagesEnabled: Bool?
    /// Leaves posts with images or video out of feeds.
    public var hidePostsWithMedia: Bool?

    public init(
        showNSFW: Bool = false, blurNSFW: Bool = true, showBotAccounts: Bool = true,
        isBotAccount: Bool = false, defaultListing: ListingType? = nil, defaultSort: PostSort? = nil,
        email: String = "", emailVerified: Bool = false, sendNotificationsToEmail: Bool = false,
        discussionLanguages: [Int] = [], twoFactorEnabled: Bool = false,
        defaultCommentSort: CommentSort? = nil, privateMessagesEnabled: Bool? = nil,
        hidePostsWithMedia: Bool? = nil
    ) {
        self.showNSFW = showNSFW
        self.blurNSFW = blurNSFW
        self.showBotAccounts = showBotAccounts
        self.isBotAccount = isBotAccount
        self.defaultListing = defaultListing
        self.defaultSort = defaultSort
        self.email = email
        self.emailVerified = emailVerified
        self.sendNotificationsToEmail = sendNotificationsToEmail
        self.discussionLanguages = discussionLanguages
        self.twoFactorEnabled = twoFactorEnabled
        self.defaultCommentSort = defaultCommentSort
        self.privateMessagesEnabled = privateMessagesEnabled
        self.hidePostsWithMedia = hidePostsWithMedia
    }
}

/// Your settings, and the languages the instance lets you choose from.
public struct AccountSettingsInfo: Hashable, Sendable {
    public var settings: AccountSettings
    /// The languages this instance allows, in the instance's order.
    public var languages: [Language]

    public init(settings: AccountSettings, languages: [Language]) {
        self.settings = settings
        self.languages = languages
    }
}

/// Only the fields that changed, so a save never overwrites a setting changed elsewhere
/// (on the web, say) since the screen was opened.
struct AccountSettingsChanges: Equatable {
    var showNSFW: Bool?
    var blurNSFW: Bool?
    var showBotAccounts: Bool?
    var isBotAccount: Bool?
    var defaultListing: ListingType?
    var defaultSort: PostSort?
    var email: String?
    var sendNotificationsToEmail: Bool?
    var discussionLanguages: [Int]?
    var defaultCommentSort: CommentSort?
    var privateMessagesEnabled: Bool?
    var hidePostsWithMedia: Bool?

    init(from old: AccountSettings, to new: AccountSettings) {
        func changed<T: Equatable>(_ path: KeyPath<AccountSettings, T>) -> T? {
            old[keyPath: path] == new[keyPath: path] ? nil : new[keyPath: path]
        }
        showNSFW = changed(\.showNSFW)
        blurNSFW = changed(\.blurNSFW)
        showBotAccounts = changed(\.showBotAccounts)
        isBotAccount = changed(\.isBotAccount)
        defaultListing = changed(\.defaultListing) ?? nil
        defaultSort = changed(\.defaultSort) ?? nil
        let trimmed = new.email.trimmingCharacters(in: .whitespacesAndNewlines)
        email = trimmed == old.email ? nil : trimmed
        sendNotificationsToEmail = changed(\.sendNotificationsToEmail)
        discussionLanguages = Set(old.discussionLanguages) == Set(new.discussionLanguages)
            ? nil : new.discussionLanguages.sorted()
        defaultCommentSort = changed(\.defaultCommentSort) ?? nil
        privateMessagesEnabled = changed(\.privateMessagesEnabled) ?? nil
        hidePostsWithMedia = changed(\.hidePostsWithMedia) ?? nil
    }

    var isEmpty: Bool {
        self == AccountSettingsChanges(from: AccountSettings(), to: AccountSettings())
    }
}

extension ListingType {
    /// Reads Lemmy's name for a listing in either API version.
    init?(lemmy raw: String?) {
        switch raw?.lowercased() {
        case "all": self = .all
        case "local": self = .local
        case "subscribed": self = .subscribed
        default: return nil
        }
    }
}

extension CommentSort {
    init?(lemmy raw: String?) {
        guard let raw else { return nil }
        self.init(rawValue: raw.lowercased())
    }
}

extension PostSort {
    /// Reads a v3 sort name such as `Hot` or `TopWeek`.
    init?(v3 raw: String?) {
        guard let raw else { return nil }
        if let simple = PostSort.simpleCases.first(where: { $0.v3 == raw }) {
            self = simple
        } else if let window = TopWindow.allCases.first(where: { $0.v3Sort == raw }) {
            self = .top(window)
        } else {
            return nil
        }
    }

    /// Reads a v4 sort name and its time range in seconds (for `top`).
    init?(v4 raw: String?, timeRange: Int?) {
        guard let raw else { return nil }
        if raw == "top" {
            let seconds = timeRange ?? 0
            self = .top(TopWindow.allCases.first { ($0.seconds ?? 0) == seconds } ?? .all)
        } else if let simple = PostSort.simpleCases.first(where: { $0.v4.sort == raw }) {
            self = simple
        } else {
            return nil
        }
    }
}
