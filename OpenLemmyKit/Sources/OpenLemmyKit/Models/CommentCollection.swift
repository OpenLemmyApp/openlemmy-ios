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

    public mutating func replace(_ comment: Comment) {
        guard let index = indexByID[comment.id] else { return }
        comments[index] = comment
    }

    public subscript(id: Int) -> Comment? {
        indexByID[id].map { comments[$0] }
    }
}
