import Foundation
import Testing
@testable import OpenLemmyKit

@Suite("Drafts")
struct DraftStoreTests {
    private func makeURL() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "drafts-\(UUID().uuidString).json")
    }

    @Test func draftsSurviveARestart() throws {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let image = SavedDraft.Image(UploadedImage(url: URL(string: "https://lemmy.test/pictrs/image/a.png")!, filename: "a.png", deleteToken: "t"))
        DraftStore(fileURL: url).save(SavedDraft(accountID: "me@lemmy.test", target: .post, title: "Hello", image: image))
        DraftStore(fileURL: url).save(SavedDraft(accountID: "me@lemmy.test", target: .comment(postID: 5, parentID: nil), body: "Reply"))

        let reopened = DraftStore(fileURL: url)
        #expect(reopened.draft(accountID: "me@lemmy.test", target: .post)?.title == "Hello")
        #expect(reopened.draft(accountID: "me@lemmy.test", target: .post)?.image?.deleteToken == "t")
        #expect(reopened.draft(accountID: "me@lemmy.test", target: .comment(postID: 5, parentID: nil))?.body == "Reply")
        #expect(reopened.draft(accountID: "me@lemmy.test", target: .comment(postID: 5, parentID: 1)) == nil)
    }

    @Test func accountsDoNotSeeEachOthersDrafts() {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = DraftStore(fileURL: url)
        store.save(SavedDraft(accountID: "a@lemmy.test", target: .post, title: "A"))
        store.save(SavedDraft(accountID: "b@lemmy.test", target: .post, title: "B"))
        #expect(store.drafts(accountID: "a@lemmy.test").map(\.title) == ["A"])

        store.removeAll(accountID: "a@lemmy.test")
        #expect(store.drafts(accountID: "a@lemmy.test").isEmpty)
        #expect(DraftStore(fileURL: url).drafts(accountID: "b@lemmy.test").map(\.title) == ["B"])
    }

    @Test func blankDraftsAreNotKept() {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = DraftStore(fileURL: url)
        store.save(SavedDraft(accountID: "a@lemmy.test", target: .post, title: "Draft"))
        store.save(SavedDraft(accountID: "a@lemmy.test", target: .post, title: "  \n", isNSFW: true))
        #expect(store.draft(accountID: "a@lemmy.test", target: .post) == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path()))
    }

    @Test func theOldestDraftsGoPastTheLimit() {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = DraftStore(fileURL: url)
        let start = Date(timeIntervalSince1970: 1_000_000)
        for index in 0...DraftStore.limit {
            store.save(SavedDraft(
                accountID: "a@lemmy.test", target: .comment(postID: index, parentID: nil),
                body: "\(index)", updated: start.addingTimeInterval(Double(index))
            ))
        }
        let kept = store.drafts(accountID: "a@lemmy.test")
        #expect(kept.count == DraftStore.limit)
        #expect(kept.last?.body == "1")
    }
}
