import Foundation

/// An image the user uploaded, with what is needed to delete it again.
public struct UploadedImage: Sendable, Hashable {
    public let url: URL
    /// pict-rs file name (Lemmy 0.19) or media file name (Lemmy 1.0).
    public let filename: String
    /// Lemmy 0.19 deletes uploads with a per-file token; Lemmy 1.0 uses the login instead.
    public let deleteToken: String?

    public init(url: URL, filename: String, deleteToken: String? = nil) {
        self.url = url
        self.filename = filename
        self.deleteToken = deleteToken
    }

    /// File names and tokens come from the server and end up in a URL path, so only
    /// plain characters are accepted. This rules out `/`, `..` and query tricks.
    static func isSafePathPart(_ text: String) -> Bool {
        !text.isEmpty && text != "." && text != ".." && text.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) && $0.isASCII || "-_.".unicodeScalars.contains($0)
        }
    }
}

/// What the user wrote in the post composer, before it is sent.
public struct PostDraft: Sendable, Hashable {
    public var communityID: Int
    public var title: String
    public var url: URL?
    public var body: String?
    public var isNSFW: Bool
    public var altText: String?
    /// The community's tags to put on the post (Lemmy 1.0 and later). `nil` sends nothing,
    /// so an edit keeps the tags as they are; an empty list takes them all off.
    public var tagIDs: [Int]?

    public init(
        communityID: Int, title: String, url: URL? = nil, body: String? = nil,
        isNSFW: Bool = false, altText: String? = nil, tagIDs: [Int]? = nil
    ) {
        self.communityID = communityID
        self.title = title
        self.url = url
        self.body = body
        self.isNSFW = isNSFW
        self.altText = altText
        self.tagIDs = tagIDs
    }

    /// Lemmy rejects titles shorter than 3 or longer than 200 characters.
    public static let titleLimit = 3...200

    public enum Problem: Equatable, Sendable {
        case titleTooShort
        case titleTooLong
        case badURL
    }

    /// The first thing the server would reject, checked here so the user sees it right away.
    public var problem: Problem? {
        let count = title.trimmingCharacters(in: .whitespacesAndNewlines).count
        if count < Self.titleLimit.lowerBound { return .titleTooShort }
        if count > Self.titleLimit.upperBound { return .titleTooLong }
        if let url, !SafeLinks.isWebURL(url) { return .badURL }
        return nil
    }

    /// Turns what the user typed in the link field into a web URL, adding `https://` when
    /// they left it out. Returns nil for anything that is not an http(s) address.
    public static func parseLink(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return nil }
        let withScheme = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: withScheme), SafeLinks.isWebURL(url),
              let host = url.host(), host.contains(".") else { return nil }
        return url
    }
}
