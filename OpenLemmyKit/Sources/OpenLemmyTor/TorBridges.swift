import Foundation

/// Which bridges Tor uses to reach the Tor network, for places where Tor itself is blocked.
public struct BridgeSettings: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, CaseIterable, Sendable {
        /// Straight to the Tor network.
        case none
        /// Through Snowflake's volunteer proxies, with the built-in Snowflake bridges.
        case snowflake
        /// The built-in obfs4 bridges.
        case obfs4
        /// Bridge lines the user pasted (obfs4 or Snowflake).
        case custom
    }

    public var mode: Mode
    public var customLines: [String]

    public init(mode: Mode = .none, customLines: [String] = []) {
        self.mode = mode
        self.customLines = customLines
    }

    /// The `Bridge` lines Tor gets. Empty means no bridges.
    public var lines: [String] {
        switch mode {
        case .none: []
        case .snowflake: BuiltInBridges.snowflake
        case .obfs4: BuiltInBridges.obfs4
        case .custom: customLines
        }
    }
}

public enum TorBridges {
    /// The transports built into the app (lyrebird's obfs4 and Snowflake).
    public static let transports: Set<String> = ["obfs4", "snowflake"]

    public struct Parsed: Equatable, Sendable {
        public var lines: [String]
        /// Lines that are not obfs4 or Snowflake bridges, as typed.
        public var rejected: [String]
    }

    /// Reads pasted bridge lines, one per line, as bridges.torproject.org hands them out
    /// (with or without a leading "Bridge"). Blank lines are skipped and duplicates dropped.
    public static func parse(_ text: String) -> Parsed {
        var lines: [String] = []
        var rejected: [String] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            if let line = normalized(trimmed) {
                if !lines.contains(line) { lines.append(line) }
            } else {
                rejected.append(trimmed)
            }
        }
        return Parsed(lines: lines, rejected: rejected)
    }

    /// One bridge line in the form Tor takes, or `nil` if it isn't a usable obfs4 or
    /// Snowflake bridge. The checks keep anything that could change the meaning of the
    /// control command (quotes, backslashes, control characters) out.
    static func normalized(_ text: String) -> String? {
        var words = text.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        if words.first?.lowercased() == "bridge" { words.removeFirst() }
        guard words.count >= 2, words.count <= 12, transports.contains(words[0].lowercased()) else { return nil }
        words[0] = words[0].lowercased()
        guard isAddress(words[1]) else { return nil }
        var rest = words.dropFirst(2)
        if let fingerprint = rest.first, !fingerprint.contains("=") {
            guard fingerprint.count == 40, fingerprint.allSatisfy(\.isHexDigit) else { return nil }
            rest = rest.dropFirst()
        }
        for argument in rest {
            guard let equals = argument.firstIndex(of: "="), equals != argument.startIndex else { return nil }
        }
        let line = words.joined(separator: " ")
        guard line.count <= 2_000,
              line.unicodeScalars.allSatisfy({ $0.isASCII && $0.value > 0x20 || $0 == " " }),
              !line.contains("\""), !line.contains("\\") else { return nil }
        // obfs4 can't work without the bridge's certificate.
        if words[0] == "obfs4", !rest.contains(where: { $0.hasPrefix("cert=") }) { return nil }
        return line
    }

    /// `1.2.3.4:443` or `[2001:db8::1]:443`.
    static func isAddress(_ text: String) -> Bool {
        guard let colon = text.lastIndex(of: ":"),
              let port = Int(text[text.index(after: colon)...]), (1...65_535).contains(port) else { return false }
        let host = text[..<colon]
        if host.hasPrefix("["), host.hasSuffix("]") {
            let inner = host.dropFirst().dropLast()
            return !inner.isEmpty && inner.allSatisfy { $0.isHexDigit || $0 == ":" }
        }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { part in
            guard let value = Int(part), part.count <= 3 else { return false }
            return (0...255).contains(value)
        }
    }

    /// The transports these lines need.
    static func transports(in lines: [String]) -> [String] {
        let used = Set(lines.compactMap { $0.split(separator: " ").first.map(String.init) })
        return transports.filter(used.contains).sorted()
    }

    /// A value for the control protocol, quoted (control-spec "QuotedString").
    static func quoted(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
