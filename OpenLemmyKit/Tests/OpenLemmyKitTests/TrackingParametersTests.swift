import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Tracking parameters")
struct TrackingParametersTests {
    private func clean(_ link: String) -> String {
        TrackingParameters.removed(from: URL(string: link)!).absoluteString
    }

    @Test func removesCommonTrackers() {
        #expect(clean("https://example.org/a?utm_source=x&utm_Medium=y&id=5#top") == "https://example.org/a?id=5#top")
        #expect(clean("https://example.org/a?fbclid=abc") == "https://example.org/a")
        #expect(clean("https://news.example/x?gclid=1&page=2&_ga=3") == "https://news.example/x?page=2")
    }

    @Test func siteSpecificOnlyOnThatSite() {
        #expect(clean("https://youtu.be/abc?si=XYZ&t=42") == "https://youtu.be/abc?t=42")
        #expect(clean("https://www.youtube.com/watch?v=abc&si=XYZ") == "https://www.youtube.com/watch?v=abc")
        #expect(clean("https://x.com/a/status/1?s=20&t=abc") == "https://x.com/a/status/1")
        // "s" and "si" mean other things elsewhere.
        #expect(clean("https://example.org/search?s=lemmy&si=1") == "https://example.org/search?s=lemmy&si=1")
    }

    @Test func leavesCleanLinksAlone() {
        for link in ["https://example.org/", "https://example.org/a?q=1&b=2", "mailto:a@example.org"] {
            #expect(clean(link) == link)
        }
    }
}
