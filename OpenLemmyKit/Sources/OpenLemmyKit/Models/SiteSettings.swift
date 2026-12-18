import Foundation

/// The instance settings an admin can change from the app. Rate limits, federation,
/// languages and themes stay in the web interface.
public struct SiteSettings: Hashable, Sendable {
    public var name: String
    /// One line under the name. `summary` on Lemmy 1.0, `description` on 0.19.
    public var summary: String
    public var sidebar: String
    public var legalInformation: String
    public var iconURL: URL?
    public var bannerURL: URL?
    public var registrationMode: RegistrationMode
    public var applicationQuestion: String
    public var emailVerificationRequired: Bool
    public var emailsAdminsAboutApplications: Bool
    public var emailsAdminsAboutReports: Bool
    public var communityCreationAdminOnly: Bool
    /// Only signed-in people can see anything.
    public var isPrivate: Bool
    public var allowsNSFW: Bool
    /// Shown to visitors before they see anything, for instances with adult content.
    public var contentWarning: String

    public init(
        name: String, summary: String = "", sidebar: String = "", legalInformation: String = "",
        iconURL: URL? = nil, bannerURL: URL? = nil, registrationMode: RegistrationMode = .open,
        applicationQuestion: String = "", emailVerificationRequired: Bool = false,
        emailsAdminsAboutApplications: Bool = false, emailsAdminsAboutReports: Bool = false,
        communityCreationAdminOnly: Bool = false, isPrivate: Bool = false, allowsNSFW: Bool = true,
        contentWarning: String = ""
    ) {
        self.name = name
        self.summary = summary
        self.sidebar = sidebar
        self.legalInformation = legalInformation
        self.iconURL = iconURL
        self.bannerURL = bannerURL
        self.registrationMode = registrationMode
        self.applicationQuestion = applicationQuestion
        self.emailVerificationRequired = emailVerificationRequired
        self.emailsAdminsAboutApplications = emailsAdminsAboutApplications
        self.emailsAdminsAboutReports = emailsAdminsAboutReports
        self.communityCreationAdminOnly = communityCreationAdminOnly
        self.isPrivate = isPrivate
        self.allowsNSFW = allowsNSFW
        self.contentWarning = contentWarning
    }
}

/// Limits Lemmy puts on the site's texts.
public enum SiteLimits {
    public static let name = 20
    public static let summary = 150
}

public enum SiteImageKind: Sendable, Hashable {
    case icon, banner
}

/// A line the front page shows at random.
public struct Tagline: Identifiable, Hashable, Sendable {
    public var id: Int
    public var content: String

    public init(id: Int, content: String) {
        self.id = id
        self.content = content
    }
}

/// What an admin fills in for a new emoji, or an edited one.
public struct CustomEmojiDraft: Hashable, Sendable {
    public var shortcode: String
    public var imageURL: URL
    public var altText: String
    public var category: String
    public var keywords: [String]

    public init(shortcode: String, imageURL: URL, altText: String, category: String, keywords: [String] = []) {
        self.shortcode = shortcode
        self.imageURL = imageURL
        self.altText = altText
        self.category = category
        self.keywords = keywords
    }

    /// Lemmy takes lowercase letters, digits and underscores, without the colons.
    public static func cleanShortcode(_ text: String) -> String {
        String(text.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") })
    }

    var cleanKeywords: [String] {
        var seen = Set<String>()
        return keywords
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

extension SiteSettings {
    /// The fields that changed, as Lemmy names them. Texts are trimmed; an empty text
    /// clears the field.
    func changes(from old: SiteSettings, version: APIVersion) -> [String: JSONValue] {
        var body: [String: JSONValue] = [:]
        func text(_ key: String, _ new: String, _ old: String) {
            let new = new.trimmingCharacters(in: .whitespacesAndNewlines)
            if new != old.trimmingCharacters(in: .whitespacesAndNewlines) { body[key] = .string(new) }
        }
        func flag(_ key: String, _ new: Bool, _ old: Bool) {
            if new != old { body[key] = .bool(new) }
        }
        text("name", name, old.name)
        text(version == .v4 ? "summary" : "description", summary, old.summary)
        text("sidebar", sidebar, old.sidebar)
        text("legal_information", legalInformation, old.legalInformation)
        text("application_question", applicationQuestion, old.applicationQuestion)
        text("content_warning", contentWarning, old.contentWarning)
        if registrationMode != old.registrationMode, let mode = registrationMode.wireName(version) {
            body["registration_mode"] = .string(mode)
        }
        flag(version == .v4 ? "email_verification_required" : "require_email_verification",
             emailVerificationRequired, old.emailVerificationRequired)
        flag("application_email_admins", emailsAdminsAboutApplications, old.emailsAdminsAboutApplications)
        flag("reports_email_admins", emailsAdminsAboutReports, old.emailsAdminsAboutReports)
        flag("community_creation_admin_only", communityCreationAdminOnly, old.communityCreationAdminOnly)
        flag("private_instance", isPrivate, old.isPrivate)
        if allowsNSFW != old.allowsNSFW {
            if version == .v4 { body["nsfw_content_disallowed"] = .bool(!allowsNSFW) } else { body["enable_nsfw"] = .bool(allowsNSFW) }
        }
        return body
    }
}

extension RegistrationMode {
    /// Lemmy 0.19 spells these in PascalCase, 1.0 in snake_case. 0.19 has no invitations.
    func wireName(_ version: APIVersion) -> String? {
        switch (self, version) {
        case (.open, .v4): "open"
        case (.open, _): "Open"
        case (.requireApplication, .v4): "require_application"
        case (.requireApplication, _): "RequireApplication"
        case (.requireInvitation, .v4): "require_invitation"
        case (.closed, .v4): "closed"
        case (.closed, _): "Closed"
        default: nil
        }
    }
}
