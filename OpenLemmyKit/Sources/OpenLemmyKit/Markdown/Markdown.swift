import Foundation

/// A block of Lemmy-flavoured Markdown.
///
/// SwiftUI's `Text` only understands inline Markdown (bold, links, code spans), so the
/// app splits text into these blocks first and lays each one out itself.
public indirect enum MarkdownBlock: Hashable, Sendable {
    case paragraph(String)
    case heading(level: Int, text: String)
    case quote([MarkdownBlock])
    case list(ordered: Bool, start: Int, items: [String])
    case code(language: String?, text: String)
    /// Lemmy's `::: spoiler Title` … `:::` container.
    case spoiler(title: String, blocks: [MarkdownBlock])
    case image(url: URL, alt: String)
    case rule
}

public enum Markdown {
    /// The first picture in the text, outside quotes and spoilers (those hide it on purpose).
    /// A text post shows it in the feed, the way a link post shows its image.
    public static func firstImage(in text: String) -> URL? {
        for block in blocks(from: text) {
            if case let .image(url, _) = block, let scheme = url.scheme?.lowercased(),
               scheme == "https" || scheme == "http" {
                return url
            }
        }
        return nil
    }

    /// The text without pictures (`![alt](url)`), for one-line previews.
    public static func removingImages(from text: String) -> String {
        text.replacing(/!\[[^\]]*\]\([^)\s]*(?:\s+"[^"]*")?\)/, with: "")
    }

    /// The text with each spoiler reduced to its title, for previews and quotes that would
    /// otherwise show what the spoiler hides.
    public static func hidingSpoilers(in text: String) -> String {
        let lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var kept: [String] = []
        var depth = 0
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let title = spoilerTitle(trimmed) {
                if depth == 0 { kept.append(title) }
                depth += 1
            } else if depth > 0 {
                if trimmed == ":::" { depth -= 1 }
            } else {
                kept.append(line)
            }
        }
        return kept.joined(separator: "\n")
    }

    public static func blocks(from text: String) -> [MarkdownBlock] {
        let lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        return parse(lines[...])
    }

    // MARK: Block parsing

    private static func parse(_ lines: ArraySlice<String>) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var index = lines.startIndex

        func flushParagraph() {
            let text = emojisAsShortcodes(paragraph.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
            paragraph.removeAll()
            guard !text.isEmpty else { return }
            if let image = standaloneImage(text) {
                blocks.append(image)
            } else {
                blocks.append(.paragraph(inlineImagesAsLinks(text)))
            }
        }

        while index < lines.endIndex {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Fenced code: ``` or ~~~
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flushParagraph()
                let fence = String(trimmed.prefix(3))
                let language = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                index += 1
                while index < lines.endIndex,
                      !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix(fence) {
                    code.append(lines[index])
                    index += 1
                }
                index += 1 // closing fence, if any
                blocks.append(.code(language: language.isEmpty ? nil : language, text: code.joined(separator: "\n")))
                continue
            }

            // Spoiler: ::: spoiler Title … :::
            if let title = spoilerTitle(trimmed) {
                flushParagraph()
                var depth = 1
                var inner: [String] = []
                index += 1
                while index < lines.endIndex {
                    let current = lines[index].trimmingCharacters(in: .whitespaces)
                    if spoilerTitle(current) != nil {
                        depth += 1
                    } else if current == ":::" {
                        depth -= 1
                        if depth == 0 { break }
                    }
                    inner.append(lines[index])
                    index += 1
                }
                index += 1 // closing :::
                blocks.append(.spoiler(title: title, blocks: parse(inner[...])))
                continue
            }

            if trimmed.isEmpty {
                flushParagraph()
                index += 1
                continue
            }

            if trimmed.hasPrefix(">") {
                flushParagraph()
                var inner: [String] = []
                while index < lines.endIndex {
                    let current = lines[index].trimmingCharacters(in: .whitespaces)
                    guard current.hasPrefix(">") else { break }
                    var stripped = current.dropFirst()
                    if stripped.first == " " { stripped = stripped.dropFirst() }
                    inner.append(String(stripped))
                    index += 1
                }
                blocks.append(.quote(parse(inner[...])))
                continue
            }

            if let heading = heading(trimmed) {
                flushParagraph()
                blocks.append(heading)
                index += 1
                continue
            }

            if isRule(trimmed) {
                flushParagraph()
                blocks.append(.rule)
                index += 1
                continue
            }

            if let first = listItem(trimmed) {
                flushParagraph()
                var items = [first.text]
                index += 1
                while index < lines.endIndex {
                    let current = lines[index]
                    let currentTrimmed = current.trimmingCharacters(in: .whitespaces)
                    if let next = listItem(currentTrimmed), next.ordered == first.ordered {
                        items.append(next.text)
                    } else if !currentTrimmed.isEmpty, current.first == " " || current.first == "\t" {
                        // Indented continuation of the previous item.
                        items[items.count - 1] += "\n" + currentTrimmed
                    } else {
                        break
                    }
                    index += 1
                }
                blocks.append(.list(ordered: first.ordered, start: first.number, items: items))
                continue
            }

            paragraph.append(line)
            index += 1
        }
        flushParagraph()
        return blocks
    }

    private static func spoilerTitle(_ line: String) -> String? {
        guard line.hasPrefix(":::") else { return nil }
        let rest = line.dropFirst(3).trimmingCharacters(in: .whitespaces)
        guard rest.lowercased().hasPrefix("spoiler") else { return nil }
        let title = rest.dropFirst("spoiler".count).trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? String(localized: "Spoiler") : title
    }

    private static func heading(_ line: String) -> MarkdownBlock? {
        let hashes = line.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes) else { return nil }
        let rest = line.dropFirst(hashes)
        guard rest.first == " " else { return nil }
        let text = rest.trimmingCharacters(in: .whitespaces)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            .trimmingCharacters(in: .whitespaces)
        return .heading(level: hashes, text: text)
    }

    private static func isRule(_ line: String) -> Bool {
        let compact = line.filter { !$0.isWhitespace }
        guard compact.count >= 3, let first = compact.first, "-*_".contains(first) else { return false }
        return compact.allSatisfy { $0 == first }
    }

    private static func listItem(_ line: String) -> (ordered: Bool, number: Int, text: String)? {
        if let first = line.first, "-*+".contains(first), line.dropFirst().first == " " {
            return (false, 1, line.dropFirst(2).trimmingCharacters(in: .whitespaces))
        }
        let digits = line.prefix { $0.isNumber }
        guard !digits.isEmpty, digits.count <= 9 else { return nil }
        let rest = line.dropFirst(digits.count)
        guard let marker = rest.first, marker == "." || marker == ")", rest.dropFirst().first == " " else { return nil }
        return (true, Int(digits) ?? 1, rest.dropFirst(2).trimmingCharacters(in: .whitespaces))
    }

    // MARK: Images

    /// `![alt](url "title")`. Built per call because `Regex` is not `Sendable`.
    private static var imagePattern: Regex<(Substring, Substring, Substring)> {
        #/!\[([^\]]*)\]\(\s*<?([^)\s>]+)>?(?:\s+"[^"]*")?\s*\)/#
    }

    private static func standaloneImage(_ text: String) -> MarkdownBlock? {
        guard let match = text.wholeMatch(of: imagePattern),
              let url = URL(string: String(match.2)),
              SafeLinks.isWebURL(url) else { return nil }
        return .image(url: url, alt: String(match.1))
    }

    /// A custom emoji, as Lemmy's web app writes it: `![alt](url "emoji shortcode")`.
    private static var emojiPattern: Regex<(Substring, Substring)> {
        #/!\[[^\]]*\]\(\s*<?[^)\s>]+>?\s+"emoji ([A-Za-z0-9_+-]+)"\s*\)/#
    }

    /// Custom emojis read as their `:shortcode:`: `Text` cannot show them inline, and as
    /// full-width pictures they would drown the sentence they sit in.
    static func emojisAsShortcodes(_ text: String) -> String {
        guard text.contains("\"emoji ") else { return text }
        return text.replacing(emojiPattern) { ":\($0.1):" }
    }

    /// `Text` cannot show images, so inline ones become links to the picture.
    private static func inlineImagesAsLinks(_ text: String) -> String {
        text.replacing(imagePattern) { match in
            let alt = match.1.isEmpty ? Substring(String(localized: "image")) : match.1
            return "[\(alt)](\(match.2))"
        }
    }
}
