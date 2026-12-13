import Foundation

/// Shared JSON coders for Lemmy responses.
///
/// Lemmy sends timestamps like `2026-12-13T08:47:51.084027Z`. Older servers sometimes
/// omit the fractional part or the trailing `Z`, so decoding tries several shapes.
enum LemmyJSON {
    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            if let date = parseDate(raw) { return date }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unrecognised date: \(raw)"
            )
        }
        return decoder
    }()

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    static func parseDate(_ raw: String) -> Date? {
        let withZone = raw.hasSuffix("Z") || raw.contains("+") ? raw : raw + "Z"
        if let date = try? Date(withZone, strategy: fractional) { return date }
        if let date = try? Date(withZone, strategy: whole) { return date }
        return nil
    }

    private static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let whole = Date.ISO8601FormatStyle()
}

/// Decodes and discards any JSON value. Used for endpoints whose response we do not need.
struct IgnoredResponse: Decodable {
    init(from decoder: any Decoder) throws {}
}

extension String {
    /// Turns an optional, possibly empty string from the API into a URL.
    var nonEmptyURL: URL? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return URL(string: trimmed)
    }

    /// `nil` when the string is empty or whitespace only.
    var nilIfBlank: String? {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self
    }
}

extension Optional where Wrapped == String {
    var nonEmptyURL: URL? { self?.nonEmptyURL }
    var nilIfBlank: String? { self?.nilIfBlank }
}
