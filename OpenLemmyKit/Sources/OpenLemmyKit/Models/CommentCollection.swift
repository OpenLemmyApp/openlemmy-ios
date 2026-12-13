import Foundation

/// All comments loaded for one post, in the order they arrived.
///
/// Lemmy caps a single comment request (300 on 0.19), so deep threads come in pieces:
/// first the post's comments, then "load more replies" requests by `parent_id`.
/// Merging by id keeps each comment once and lets the tree be rebuilt from scratch.
public struct CommentCollection: Sendable, Hashable {
    public private(set) var comments: [Comment] = []
    private var indexByID: [Int: Int] = [:]

    public init(_ comments: [Comment] = []) {
        merge(comments)
    }

    public var isEmpty: Bool { comments.isEmpty }

    public var tree: [CommentNode] { CommentTree.build(comments) }

    /// Adds new comments and replaces ones we already have with the fresher copy.
    public mutating func merge(_ incoming: [Comment]) {
        for comment in incoming {
            if let index = indexByID[comment.id] {
                comments[index] = comment
            } else {
                indexByID[comment.id] = comments.count
                comments.append(comment)
            }
        }
    }

    /// Adds a comment the user just wrote and counts it in its ancestors' reply counts,
    /// so the thread does not think a reply is missing.
    public mutating func insertNew(_ comment: Comment) {
        guard indexByID[comment.id] == nil else { return replace(comment) }
        for ancestor in comment.path.dropLast() {
            if let index = indexByID[ancestor] { comments[index].childCount += 1 }
        }
        merge([comment])
    }

    public mutating func replace(_ comment: Comment) {
        guard let index = indexByID[comment.id] else { return }
        comments[index] = comment
    }

    public subscript(id: Int) -> Comment? {
        indexByID[id].map { comments[$0] }
    }
}
