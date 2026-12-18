import SwiftUI
import OpenLemmyKit

/// A sheet that a list row asks for: editing your post, reporting something, or moderating.
enum RowSheet: Identifiable {
    case editPost(Post)
    case report(ReportTarget)
    case remove(RemovalTarget)
    case ban(BanTarget)
    case votes(RemovalTarget)
    case warn(RemovalTarget)
    case moderatorEdit(Post)
    case instanceBan(InstanceBanTarget)
    case purgePost(Post)
    case purgeComment(Comment)

    var id: String {
        switch self {
        case let .editPost(post): "edit-\(post.id)"
        case let .report(target): "report-\(target.id)"
        case let .remove(target): "remove-\(target.id)"
        case let .ban(target): "ban-\(target.id)"
        case let .votes(target): "votes-\(target.id)"
        case let .warn(target): "warn-\(target.id)"
        case let .moderatorEdit(post): "mod-edit-\(post.id)"
        case let .instanceBan(target): "instance-ban-\(target.id)"
        case let .purgePost(post): "purge-post-\(post.id)"
        case let .purgeComment(comment): "purge-comment-\(comment.id)"
        }
    }
}

extension EnvironmentValues {
    /// Set by `rowSheets()` on a list. Rows use it instead of presenting a sheet themselves.
    @Entry var presentRowSheet: ((RowSheet) -> Void)?
}

extension View {
    /// Presents the sheets that rows of this list ask for.
    ///
    /// A sheet presented from inside a list row takes on that row's surroundings, and its
    /// form then draws section footers as rows (seen with the post editor opened from a
    /// card's "…" menu). Presented from the list itself, it looks as it should.
    func rowSheets() -> some View {
        modifier(RowSheetsModifier())
    }
}

/// The admin's sheets, shared by `rowSheets()` and the post menu.
struct AdminRowSheet: View {
    let sheet: RowSheet
    @Environment(HomeModel.self) private var home

    var body: some View {
        switch sheet {
        case let .instanceBan(target):
            InstanceBanSheet(target: target)
        case let .purgePost(post):
            PurgeSheet(subject: .post(post)) {
                // Lists drop deleted posts, which is the closest the app has to "gone".
                var gone = post
                gone.isDeleted = true
                home.postChanged(gone)
            }
        case let .purgeComment(comment):
            PurgeSheet(subject: .comment(comment)) {
                var gone = comment
                gone.isDeleted = true
                home.commentChanged(gone)
            }
        default:
            EmptyView()
        }
    }
}

private struct RowSheetsModifier: ViewModifier {
    @Environment(HomeModel.self) private var home
    @State private var sheet: RowSheet?

    func body(content: Content) -> some View {
        content
            .environment(\.presentRowSheet) { sheet = $0 }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case let .editPost(post):
                    PostComposer(editing: post) { saved in home.postChanged(saved) }
                case let .report(target):
                    ReportSheet(target: target)
                case let .remove(target):
                    RemoveSheet(target: target)
                case let .ban(target):
                    BanSheet(target: target)
                case let .votes(target):
                    VotesSheet(target: target)
                case let .warn(target):
                    WarnSheet(target: target)
                case let .moderatorEdit(post):
                    ModeratorEditSheet(post: post)
                case .instanceBan, .purgePost, .purgeComment:
                    AdminRowSheet(sheet: sheet)
                }
            }
    }
}
