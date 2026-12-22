import Foundation
import OpenLemmyKit
import SwiftUI

extension Date {
    /// Short Reddit-style age: `now`, `5m`, `3h`, `2d`, `4mo`, `1y`.
    var shortAge: String {
        let seconds = max(Date.now.timeIntervalSince(self), 0)
        let minute = 60.0, hour = 3600.0, day = 86_400.0
        switch seconds {
        case ..<minute: return String(localized: "now")
        case ..<hour: return String(localized: "\(Int(seconds / minute))m")
        case ..<day: return String(localized: "\(Int(seconds / hour))h")
        case ..<(30 * day): return String(localized: "\(Int(seconds / day))d")
        case ..<(365 * day): return String(localized: "\(Int(seconds / (30 * day)))mo")
        default: return String(localized: "\(Int(seconds / (365 * day)))y")
        }
    }
}

extension Int {
    /// `1234` → `1.2K`.
    var compact: String {
        formatted(.number.notation(.compactName))
    }

    /// A short count with its noun, as in "12K members", and its own words for one
    /// ("1 member"): a compact count is text, so the catalog can't choose the plural.
    func compactLabel(one: LocalizedStringKey, other: (String) -> LocalizedStringKey) -> LocalizedStringKey {
        self == 1 ? one : other(compact)
    }
}

extension String {
    /// Markdown for display. Falls back to plain text if parsing fails.
    var markdown: AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        return (try? AttributedString(markdown: self, options: options)) ?? AttributedString(self)
    }

    /// One line of plain text for previews: no headings, quotes, list marks, links or emphasis.
    var markdownPreview: String {
        let shown = Markdown.hidingSpoilers(in: Markdown.removingImages(from: self))
        let lines = shown.components(separatedBy: .newlines).compactMap { line -> String? in
            var line = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") || line.hasPrefix(":::") || line.allSatisfy({ "-*_=".contains($0) }) { return nil }
            while let first = line.first, "#>".contains(first) { line.removeFirst(); line = line.trimmingCharacters(in: .whitespaces) }
            for mark in ["- ", "* ", "+ "] where line.hasPrefix(mark) { line.removeFirst(2) }
            return line.isEmpty ? nil : line
        }
        let joined = lines.joined(separator: " ")
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        guard let parsed = try? AttributedString(markdown: joined, options: options) else { return joined }
        return String(parsed.characters)
    }
}
