import Foundation

/// What people type to find a community: a word, a name, or an address such as
/// `test@lemmy.ml`, `!test@lemmy.ml` or `c/test@lemmy.ml`. Lemmy's search only matches
/// names and titles, so the address is split and the instance used to rank the results.
public struct CommunitySearchTerm: Sendable, Equatable {
    /// What is sent to the server.
    public let query: String
    public let name: String
    public let host: String?

    public init(_ raw: String) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["!", "c/", "/c/"] where text.lowercased().hasPrefix(prefix) {
            text.removeFirst(prefix.count)
        }
        let parts = text.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)
        if parts.count == 2, !parts[0].isEmpty, parts[1].contains(".") {
            name = String(parts[0])
            host = parts[1].lowercased()
        } else {
            name = text
            host = nil
        }
        query = name
    }

    /// For an address, makes sure the community itself is first even when the server's
    /// search missed it: small instances only return what their index happens to hold.
    /// A failed lookup (unknown community) leaves the results as they are.
    public func addingExactMatch(
        to results: [Community],
        lookup: (String) async throws -> Community
    ) async throws -> [Community] {
        guard let host, !name.isEmpty else { return results }
        if let first = results.first, first.name.lowercased() == name.lowercased(), first.host?.lowercased() == host {
            return results
        }
        guard let exact = try? await lookup("\(name)@\(host)") else { return results }
        return [exact] + results.filter { $0.id != exact.id }
    }

    /// Exact matches first (name and instance, then name alone); otherwise the server's order.
    public func ranked(_ communities: [Community]) -> [Community] {
        let wanted = name.lowercased()
        func score(_ community: Community) -> Int {
            let sameName = community.name.lowercased() == wanted
            let sameHost = host != nil && community.host?.lowercased() == host
            switch (sameName, sameHost) {
            case (true, true): return 0
            case (true, false): return host == nil ? 0 : 1
            case (false, true): return 2
            default: return 3
            }
        }
        return communities.enumerated()
            .sorted { (score($0.element), $0.offset) < (score($1.element), $1.offset) }
            .map(\.element)
    }
}
