import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Project documents")
struct ProjectDocumentsTests {
    @Test func readsFromTheRepository() async throws {
        let log = RequestLog()
        let session = StubProtocol.session { request in
            log.add(request)
            return request.url?.lastPathComponent == "PRIVACY.md" ? (200, "# Privacy\n\nNothing is collected.") : (404, "")
        }
        let docs = ProjectDocuments(session: session)
        let text = try await docs.text(of: .privacy)
        #expect(text.hasPrefix("# Privacy"))
        await #expect(throws: ProjectDocuments.Failure.notPublished) { try await docs.text(of: .terms) }

        let first = try #require(log.requests.first?.url)
        #expect(first.absoluteString == "https://raw.githubusercontent.com/OpenLemmyApp/openlemmy-ios/main/PRIVACY.md")
        for request in log.requests {
            #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        }
        #expect(ProjectDocuments.Document.terms.webURL.absoluteString
                == "https://github.com/OpenLemmyApp/openlemmy-ios/blob/main/TERMS.md")
    }
}
