import Foundation
import Observation
import OpenLemmyKit

/// A paged list of comments shown outside their posts (a profile, saved comments).
@MainActor
@Observable
final class CommentPageModel {
    typealias Loader = @MainActor (any LemmyClient, String?) async throws -> Page<Comment>

    private(set) var comments: [Comment] = []
    private(set) var isLoading = false
    private(set) var error: String?
    private(set) var reachedEnd = false
    private(set) var hasLoaded = false

    private let loader: Loader
    private var cursor: String?
    private var generation = 0

    init(loader: @escaping Loader) {
        self.loader = loader
    }

    func reload(using client: (any LemmyClient)?) async {
        generation += 1
        cursor = nil
        reachedEnd = false
        error = nil
        await loadPage(using: client, replacing: true)
    }

    func loadMoreIfNeeded(current comment: Comment, using client: (any LemmyClient)?) async {
        guard !isLoading, !reachedEnd, comment.id == comments.last?.id else { return }
        // Apart from the row's task, which ends when a fast scroll moves the row away.
        await Task { await loadPage(using: client, replacing: false) }.value
    }

    private func loadPage(using client: (any LemmyClient)?, replacing: Bool) async {
        guard let client else { return }
        let started = generation
        isLoading = true
        defer { if started == generation { isLoading = false } }
        do {
            let page = try await loader(client, cursor)
            guard started == generation else { return }
            if replacing {
                comments = page.items
            } else {
                let known = Set(comments.map(\.id))
                comments.append(contentsOf: page.items.filter { !known.contains($0.id) })
            }
            cursor = page.nextCursor
            reachedEnd = page.nextCursor == nil || page.items.isEmpty
            hasLoaded = true
        } catch {
            guard started == generation else { return }
            self.error = error.shownMessage
        }
    }
}
