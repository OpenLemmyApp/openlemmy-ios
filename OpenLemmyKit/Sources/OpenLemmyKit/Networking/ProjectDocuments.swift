import Foundation

/// The project's own texts (privacy policy, terms, acknowledgements), read from the
/// repository on GitHub so they can change without an app update and aren't built in.
///
/// Like the other outside services it goes the user's chosen way (Tor when on), sends no
/// cookies and follows no redirect off GitHub's file host.
public final class ProjectDocuments: @unchecked Sendable {
    public enum Document: String, CaseIterable, Sendable, Hashable, Identifiable {
        case privacy = "PRIVACY.md"
        case terms = "TERMS.md"
        case acknowledgements = "ACKNOWLEDGEMENTS.md"

        public var id: Self { self }

        /// Where the text is shown on GitHub, for reading it in a browser.
        public var webURL: URL {
            ProjectDocuments.repository.appending(path: "blob/main/\(rawValue)")
        }
    }

    public enum Failure: Error, Equatable {
        /// Not in the repository yet (or the repository isn't public yet).
        case notPublished
        case http(Int)
        case unexpectedAnswer
    }

    nonisolated(unsafe) public private(set) static var shared = ProjectDocuments(network: .direct)

    public static func configure(_ network: NetworkConfiguration) {
        shared.invalidate()
        shared = ProjectDocuments(network: network)
    }

    public static let repository = URL(string: "https://github.com/OpenLemmyApp/openlemmy-ios/")!
    static let files = URL(string: "https://raw.githubusercontent.com/OpenLemmyApp/openlemmy-ios/main/")!

    private let session: URLSession

    public convenience init(network: NetworkConfiguration) {
        self.init(session: network.makeThirdPartySession())
    }

    init(session: URLSession) {
        self.session = session
    }

    public func invalidate() {
        session.invalidateAndCancel()
    }

    /// The document's Markdown.
    public func text(of document: Document) async throws -> String {
        var request = URLRequest(url: Self.files.appending(path: document.rawValue))
        request.setValue("text/plain", forHTTPHeaderField: "Accept")
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request, delegate: RedirectGuard.shared)
        } catch {
            throw HTTPClient.transportError(error)
        }
        guard let http = response as? HTTPURLResponse else { throw Failure.unexpectedAnswer }
        if http.statusCode == 404 { throw Failure.notPublished }
        guard (200..<300).contains(http.statusCode) else { throw Failure.http(http.statusCode) }
        // A policy is short; anything huge or not text is not what we asked for.
        guard data.count < 512 * 1024, let text = String(data: data, encoding: .utf8) else {
            throw Failure.unexpectedAnswer
        }
        return text
    }
}
