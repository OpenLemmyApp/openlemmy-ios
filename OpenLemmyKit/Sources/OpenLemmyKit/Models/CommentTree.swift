import Foundation

/// A comment with its replies, built from Lemmy's flat comment list.
public struct CommentNode: Identifiable, Hashable, Sendable {
    public var comment: Comment
    public var children: [CommentNode]

    public var id: Int { comment.id }

    /// Replies the server has but did not send because of `max_depth`.
    public var hiddenReplyCount: Int {
        max(comment.childCount - descendantCount, 0)
    }

    /// Missing replies that belong right under this comment rather than deeper down.
    /// Lemmy's `child_count` counts every descendant, so without this a parent would
    /// keep offering "more replies" that are really missing further down the thread.
    public var ownHiddenReplyCount: Int {
        max(hiddenReplyCount - children.reduce(0) { $0 + $1.hiddenReplyCount }, 0)
    }

    public var descendantCount: Int {
        children.reduce(children.count) { $0 + $1.descendantCount }
    }
}

public enum CommentTree {
    /// Nests comments by their `path`, keeping the server's order among siblings.
    /// Comments whose parent is missing become roots, so nothing is dropped.
    public static func build(_ comments: [Comment]) -> [CommentNode] {
        let ids = Set(comments.map(\.id))
        var childrenByParent: [Int: [Comment]] = [:]
        var roots: [Comment] = []
        for comment in comments {
            if let parent = comment.parentID, ids.contains(parent) {
                childrenByParent[parent, default: []].append(comment)
            } else {
                roots.append(comment)
            }
        }

        func node(for comment: Comment) -> CommentNode {
            CommentNode(
                comment: comment,
                children: (childrenByParent[comment.id] ?? []).map(node(for:))
            )
        }
        return roots.map(node(for:))
    }

    /// Depth-first list for showing the tree in a `List`, skipping collapsed branches.
    public static func flatten(_ nodes: [CommentNode], collapsed: Set<Int> = []) -> [CommentNode] {
        var result: [CommentNode] = []
        func walk(_ node: CommentNode) {
            result.append(node)
            guard !collapsed.contains(node.id) else { return }
            node.children.forEach(walk)
        }
        nodes.forEach(walk)
        return result
    }
}
