import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Markdown blocks")
struct MarkdownTests {
    @Test func customEmojisReadAsShortcodes() {
        let blocks = Markdown.blocks(from: "Great ![party](https://x.y/p.png \"emoji party\") job\n\n![wave](https://x.y/w.png \"emoji wave_hi\")\n\n![cat](https://x.y/c.png \"a cat\")")
        #expect(blocks == [
            .paragraph("Great :party: job"),
            .paragraph(":wave_hi:"),
            .image(url: URL(string: "https://x.y/c.png")!, alt: "cat"),
        ])
    }

    @Test func textPostsShowTheirFirstPictureInFeeds() {
        var post = Post(id: 1, title: "t", published: .now, creator: Person(id: 1, name: "p"), community: Community(id: 1, name: "c", title: "c"))
        post.body = "> ![quoted](https://x.y/q.png)\n\nLook:\n\n![a gif](https://x.y/cat.gif)\n\n![second](https://x.y/2.png)"
        #expect(post.media == .none)
        #expect(post.feedMedia == .image(URL(string: "https://x.y/cat.gif")!))
        post.body = "![local](file:///etc/passwd)"
        #expect(post.feedMedia == .none)
        post.body = "Just words"
        #expect(post.feedMedia == .none)
        // A link post keeps its own media.
        post.body = "![a](https://x.y/a.png)"
        post.url = URL(string: "https://example.org/page")
        #expect(post.feedMedia == post.media)
    }

    @Test func previewsLeavePicturesOut() {
        #expect(Markdown.removingImages(from: "Hi ![cat](https://x.y/c.gif) there ![e](https://x.y/e.png \"emoji e\")") == "Hi  there ")
        #expect(Markdown.removingImages(from: "[a link](https://x.y)") == "[a link](https://x.y)")
    }

    @Test func spoilersHiddenInPreviews() {
        let text = "Before\n::: spoiler Ending\nthe secret\n::: spoiler Deeper\nmore\n:::\nstill hidden\n:::\nAfter"
        #expect(Markdown.hidingSpoilers(in: text) == "Before\nEnding\nAfter")
        // Unclosed: everything after the opening stays hidden.
        #expect(Markdown.hidingSpoilers(in: "A\n:::spoiler\nsecret") == "A\nSpoiler")
        #expect(Markdown.hidingSpoilers(in: "No spoiler ::: here") == "No spoiler ::: here")
    }

    @Test func paragraphsSplitOnBlankLines() {
        let blocks = Markdown.blocks(from: "First line\nsame paragraph\n\nSecond paragraph\n\n\n")
        #expect(blocks == [.paragraph("First line\nsame paragraph"), .paragraph("Second paragraph")])
    }

    @Test func quotesNestAndKeepInlineMarkdown() {
        let blocks = Markdown.blocks(from: "> The **majority** said\n> more\n>\n> > inner\n\nAfter")
        #expect(blocks == [
            .quote([.paragraph("The **majority** said\nmore"), .quote([.paragraph("inner")])]),
            .paragraph("After"),
        ])
    }

    @Test func lists() {
        let blocks = Markdown.blocks(from: "- one\n- two\n  continued\n\n3. three\n4) four")
        #expect(blocks == [
            .list(ordered: false, start: 1, items: ["one", "two\ncontinued"]),
            .list(ordered: true, start: 3, items: ["three", "four"]),
        ])
    }

    @Test func headingsRulesAndNotHeadings() {
        let blocks = Markdown.blocks(from: "# Title #\n###### Small\n#hashtag\n---\n***")
        #expect(blocks == [
            .heading(level: 1, text: "Title"),
            .heading(level: 6, text: "Small"),
            .paragraph("#hashtag"),
            .rule,
            .rule,
        ])
    }

    @Test func fencedCodeKeepsContentVerbatim() {
        let blocks = Markdown.blocks(from: "```swift\nlet x = 1\n\n> not a quote\n```\nafter")
        #expect(blocks == [
            .code(language: "swift", text: "let x = 1\n\n> not a quote"),
            .paragraph("after"),
        ])
    }

    @Test func unclosedFenceRunsToEnd() {
        #expect(Markdown.blocks(from: "```\ncode") == [.code(language: nil, text: "code")])
    }

    @Test func spoilersIncludingNested() {
        let text = """
        ::: spoiler 1. Be Respectful
        Rule text
        ::: spoiler inner
        hidden
        :::
        :::
        Outside
        """
        #expect(Markdown.blocks(from: text) == [
            .spoiler(title: "1. Be Respectful", blocks: [
                .paragraph("Rule text"),
                .spoiler(title: "inner", blocks: [.paragraph("hidden")]),
            ]),
            .paragraph("Outside"),
        ])
    }

    @Test func standaloneAndInlineImages() {
        let url = URL(string: "https://lemmy.world/pictrs/image/a.png")!
        #expect(Markdown.blocks(from: "![cat](https://lemmy.world/pictrs/image/a.png)") == [.image(url: url, alt: "cat")])
        #expect(Markdown.blocks(from: "look ![](https://x.org/a.png) here") == [.paragraph("look [image](https://x.org/a.png) here")])
    }

    @Test func imagesWithUnsafeSchemesAreNotImages() {
        let blocks = Markdown.blocks(from: "![x](file:///etc/passwd)")
        #expect(blocks == [.paragraph("[x](file:///etc/passwd)")])
    }

    @Test func windowsLineEndings() {
        #expect(Markdown.blocks(from: "a\r\n\r\nb") == [.paragraph("a"), .paragraph("b")])
    }
}

@Suite("Safe links")
struct SafeLinkTests {
    @Test(arguments: ["https://a.org", "http://a.org/x", "mailto:a@b.org", "HTTPS://A.ORG"])
    func allowed(_ raw: String) {
        #expect(SafeLinks.isAllowed(URL(string: raw)!))
    }

    @Test(arguments: ["tel:123", "sms:123", "javascript:alert(1)", "file:///etc/passwd", "someapp://do-something", "data:text/html,hi"])
    func blocked(_ raw: String) {
        #expect(!SafeLinks.isAllowed(URL(string: raw)!))
    }

    @Test func resolvesLemmyRelativeLinks() {
        let url = URL(string: "/c/memes@lemmy.world")!
        #expect(SafeLinks.resolve(url, relativeTo: "lemmy.ml")?.absoluteString == "https://lemmy.ml/c/memes@lemmy.world")
        #expect(SafeLinks.resolve(URL(string: "tel:1")!, relativeTo: "lemmy.ml") == nil)
        #expect(SafeLinks.resolve(url, relativeTo: nil) == nil)
    }
}

@Suite("Comment collection")
struct CommentCollectionTests {
    private func comment(_ id: Int, path: [Int], score: Int = 0, children: Int = 0) -> OpenLemmyKit.Comment {
        OpenLemmyKit.Comment(id: id, postID: 1, content: "c\(id)", path: path, published: .now,
                creator: Person(id: 1, name: "a"), score: score, childCount: children)
    }

    @Test func loadingRepliesMergesWithoutDuplicates() {
        var collection = CommentCollection([
            comment(1, path: [1], children: 3),
            comment(2, path: [2]),
        ])
        #expect(collection.tree.first?.hiddenReplyCount == 3)

        // A parent_id request returns the parent again plus its replies.
        collection.merge([
            comment(1, path: [1], score: 5, children: 3),
            comment(10, path: [1, 10], children: 1),
            comment(11, path: [1, 10, 11]),
            comment(12, path: [1, 12]),
        ])

        #expect(collection.comments.map(\.id) == [1, 2, 10, 11, 12])
        #expect(collection[1]?.score == 5)
        let root = collection.tree[0]
        #expect(root.children.map(\.id) == [10, 12])
        #expect(root.hiddenReplyCount == 0)
        #expect(CommentTree.flatten(collection.tree).map(\.id) == [1, 10, 11, 12, 2])
        #expect(CommentTree.flatten(collection.tree, collapsed: [1]).map(\.id) == [1, 2])
    }

    @Test func hiddenRepliesAreOfferedWhereTheyAreMissing() {
        // 1 has 4 descendants: 10 (loaded, which has 2 of its own, only 1 loaded) and 12 (loaded),
        // so 1 is missing nothing directly and 10 is missing one reply.
        let collection = CommentCollection([
            comment(1, path: [1], children: 4),
            comment(10, path: [1, 10], children: 2),
            comment(11, path: [1, 10, 11]),
            comment(12, path: [1, 12]),
        ])
        let root = collection.tree[0]
        #expect(root.hiddenReplyCount == 1)
        #expect(root.ownHiddenReplyCount == 0)
        #expect(root.children[0].ownHiddenReplyCount == 1)
    }

    @Test func replaceOnlyTouchesKnownComments() {
        var collection = CommentCollection([comment(1, path: [1])])
        collection.replace(comment(1, path: [1], score: 9))
        collection.replace(comment(99, path: [99]))
        #expect(collection.comments.map(\.score) == [9])
    }
}
