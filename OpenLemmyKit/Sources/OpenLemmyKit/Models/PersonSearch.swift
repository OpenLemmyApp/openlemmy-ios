import Foundation

/// What someone typed to find a person: `name`, `@name@host`, `u/name@host`.
public struct PersonSearchTerm: Sendable, Equatable {
    public let name: String
    public let host: String?

    public init(_ raw: String) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["@", "/u/", "u/"] where text.lowercased().hasPrefix(prefix) {
            text.removeFirst(prefix.count)
            break
        }
        let parts = text.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)
        if parts.count == 2, !parts[0].isEmpty, parts[1].contains("."), !parts[1].contains("@") {
            name = String(parts[0])
            host = parts[1].lowercased()
        } else {
            name = text
            host = nil
        }
    }

    /// `@name@host`, which Lemmy can look up on other instances; nil without a host.
    public var handle: String? { host.map { "@\(name)@\($0)" } }

    /// Exact matches first (name and instance, then name alone); otherwise the server's order.
    public func ranked(_ people: [Person]) -> [Person] {
        let wanted = name.lowercased()
        func score(_ person: Person) -> Int {
            let sameName = person.name.lowercased() == wanted
            let sameHost = host != nil && person.host?.lowercased() == host
            switch (sameName, sameHost) {
            case (true, true): return 0
            case (true, false): return host == nil ? 0 : 1
            case (false, true): return 2
            default: return 3
            }
        }
        var seen = Set<Int>()
        return people.enumerated()
            .sorted { (score($0.element), $0.offset) < (score($1.element), $1.offset) }
            .map(\.element)
            .filter { seen.insert($0.id).inserted }
    }
}
