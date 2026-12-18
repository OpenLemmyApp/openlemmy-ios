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

    var id: String {
        switch self {
        case let .editPost(post): "edit-\(post.id)"
        case let .report(target): "report-\(target.id)"
        case let .remove(target): "remove-\(target.id)"
        case let .ban(target): "ban-\(target.id)"
        case let .votes(target): "votes-\(target.id)"
        case let .warn(target): "warn-\(target.id)"
        case let .moderatorEdit(post): "mod-edit-\(post.id)"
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
                }
            }
    }
}
