import Foundation
import Testing

/// Reads the app's own source: every request must leave through the sessions that
/// `NetworkConfiguration` makes, or a proxy such as Tor would miss it.
@Suite("One way out")
struct NetworkPathTests {
    private static let repo = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// Every Swift file of the app and the kit, with its text, comments left out.
    private func sources() throws -> [(path: String, text: String)] {
        var found: [(String, String)] = []
        for folder in ["OpenLemmy", "OpenLemmyKit/Sources"] {
            let root = Self.repo.appending(path: folder)
            let walker = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
            for case let file as URL in walker where file.pathExtension == "swift" {
                let code = try String(contentsOf: file, encoding: .utf8)
                    .split(separator: "\n", omittingEmptySubsequences: false)
                    .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                    .joined(separator: "\n")
                found.append((file.path().replacingOccurrences(of: Self.repo.path(), with: ""), code))
            }
        }
        #expect(found.count > 50, "the source tree was found")
        return found
    }

    @Test func noRequestsAroundThePipeline() throws {
        for (path, code) in try sources() {
            #expect(!code.contains("AsyncImage("), "\(path): use RemoteImage")
            #expect(!code.contains("URLSession.shared"), "\(path): use a session from NetworkConfiguration")
            if !path.hasSuffix("Networking/HTTPClient.swift"), !path.hasSuffix("Networking/ImagePipeline.swift") {
                #expect(!code.contains("URLSession(configuration"), "\(path): sessions are made in NetworkConfiguration only")
            }
            // The player would fetch a web address itself; it only gets files VideoStore downloaded.
            #expect(!code.contains("AVPlayer(url:"), "\(path): give the player a downloaded file")
            // Attachments reads a picked video file, and checks it is one, to strip its details.
            if !path.hasSuffix("Components/InlineVideoView.swift"), !path.hasSuffix("Components/Attachments.swift") {
                #expect(!code.contains("AVURLAsset(url:"), "\(path): videos play through InlineVideoView")
            }
            // Leaving the app skips Tor; the only places allowed to are the ones that ask first.
            if !path.hasSuffix("Privacy/ExternalLinks.swift") {
                #expect(!code.contains("UIApplication.shared.open("), "\(path): open links through openURL, which asks first when Tor is on")
                // Safari views don't use the app's proxy either.
                #expect(!code.contains("SFSafariViewController("), "\(path): Safari views open through externalLinks, which skips them under Tor")
            }
            // The sign-in page is the one web view; a proxy has to be set on it as well.
            if !path.hasSuffix("Onboarding/OAuthSignInView.swift") {
                #expect(!code.contains("WKWebView("), "\(path): a new web view needs the network setting")
            }
        }
    }
}
