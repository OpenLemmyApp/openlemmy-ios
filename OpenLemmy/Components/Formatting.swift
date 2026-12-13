import Foundation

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
}
