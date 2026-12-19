import Foundation

/// A hand-picked starting point for people who have never heard of instances.
///
/// The app asks each suggested instance for live details (sign-up mode, active users)
/// before showing them, so this list only needs hosts and a short blurb.
public struct SuggestedInstance: Identifiable, Hashable, Sendable {
    public enum Category: String, CaseIterable, Sendable {
        case general, tech, regional, interest
    }

    public var host: String
    public var category: Category
    /// BCP 47 codes for the main languages spoken there.
    public var languages: [String]
    public var blurb: String

    public var id: String { host }
}

public enum InstanceDirectory {
    public static let suggestions: [SuggestedInstance] = [
        .init(host: "lemmy.world", category: .general, languages: ["en"],
              blurb: String(localized: "The largest general-purpose instance.")),
        .init(host: "lemmy.ml", category: .general, languages: ["en"],
              blurb: String(localized: "Run by Lemmy's developers. Focus on free software and privacy.")),
        .init(host: "sh.itjust.works", category: .general, languages: ["en"],
              blurb: String(localized: "A large general instance.")),
        .init(host: "lemmy.zip", category: .general, languages: ["en"],
              blurb: String(localized: "A general instance with a wide mix of communities.")),
        .init(host: "discuss.tchncs.de", category: .general, languages: ["en", "de"],
              blurb: String(localized: "A general instance hosted in Germany.")),
        .init(host: "programming.dev", category: .tech, languages: ["en"],
              blurb: String(localized: "For programmers and everything around software.")),
        .init(host: "lemmy.sdf.org", category: .tech, languages: ["en"],
              blurb: String(localized: "Run by the long-standing SDF public access UNIX system.")),
        .init(host: "lemmy.ca", category: .regional, languages: ["en", "fr"],
              blurb: String(localized: "For Canadians, open to everyone.")),
        .init(host: "feddit.org", category: .regional, languages: ["de"],
              blurb: String(localized: "The main German-speaking instance.")),
        .init(host: "aussie.zone", category: .regional, languages: ["en"],
              blurb: String(localized: "For Australians and friends.")),
        .init(host: "sopuli.xyz", category: .regional, languages: ["en", "fi"],
              blurb: String(localized: "A general instance hosted in Finland.")),
        .init(host: "lemmy.blahaj.zone", category: .interest, languages: ["en"],
              blurb: String(localized: "An LGBTQ+ friendly community.")),
        .init(host: "slrpnk.net", category: .interest, languages: ["en"],
              blurb: String(localized: "Solarpunk, climate and sustainable living.")),
    ]
}
