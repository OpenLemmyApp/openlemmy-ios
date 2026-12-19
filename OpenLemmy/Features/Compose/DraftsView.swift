import SwiftUI
import OpenLemmyKit

/// Settings → Drafts: posts and replies started and not sent, kept on this phone.
struct DraftsView: View {
    @Environment(AppModel.self) private var app
    @State private var drafts: [SavedDraft] = []
    @State private var isComposingPost = false

    var body: some View {
        List {
            ForEach(drafts) { draft in
                row(draft)
                    .swipeActions {
                        Button("Delete", systemImage: "trash", role: .destructive) { delete(draft) }
                    }
            }
        }
        .overlay {
            if drafts.isEmpty {
                ContentUnavailableView(
                    "No drafts", systemImage: "doc.text",
                    description: Text("When you close a post or reply without sending it, it waits here.")
                )
            }
        }
        .navigationTitle("Drafts")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .sheet(isPresented: $isComposingPost, onDismiss: reload) {
            PostComposer { _ in }
        }
    }

    @ViewBuilder
    private func row(_ draft: SavedDraft) -> some View {
        switch draft.target {
        case .post:
            Button { isComposingPost = true } label: {
                DraftRow(draft: draft, kind: "New post")
            }
            .foregroundStyle(.primary)
        case let .comment(postID, parentID):
            NavigationLink(value: HomeRoute.postID(postID)) {
                DraftRow(draft: draft, kind: parentID == nil ? "Comment on" : "Reply to")
            }
        }
    }

    private func reload() {
        guard let account = app.activeAccount, !account.isGuest else {
            drafts = []
            return
        }
        drafts = app.drafts.drafts(accountID: account.id)
    }

    private func delete(_ draft: SavedDraft) {
        if let image = draft.image, let client = app.client {
            Task { try? await client.deleteImage(image.uploaded) }
        }
        app.drafts.remove(accountID: draft.accountID, target: draft.target)
        reload()
    }
}

private struct DraftRow: View {
    let draft: SavedDraft
    let kind: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(kind)
                if !draft.context.isEmpty {
                    Text(draft.context).lineLimit(1)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if case .post = draft.target, !draft.title.isEmpty {
                Text(draft.title).font(.headline).lineLimit(2)
            }
            if !draft.body.isEmpty {
                Text(draft.body.markdownPreview).font(.subheadline).lineLimit(3)
            }
            Text(draft.updated, format: .relative(presentation: .named))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }
}
