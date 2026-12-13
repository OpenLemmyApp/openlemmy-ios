import SwiftUI
import OpenLemmyKit

/// What the comment composer is writing.
enum CommentComposerTarget: Identifiable {
    case replyToPost(Post)
    case replyToComment(Comment)
    case edit(Comment)

    var id: String {
        switch self {
        case let .replyToPost(post): "post-\(post.id)"
        case let .replyToComment(comment): "reply-\(comment.id)"
        case let .edit(comment): "edit-\(comment.id)"
        }
    }
}

struct CommentComposer: View {
    let target: CommentComposerTarget
    /// Called with the comment as the server stored it.
    let onDone: (Comment) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var isSending = false
    @State private var error: String?
    @State private var isConfirmingDiscard = false
    @FocusState private var isFocused: Bool

    private let originalText: String

    init(target: CommentComposerTarget, onDone: @escaping (Comment) -> Void) {
        self.target = target
        self.onDone = onDone
        if case let .edit(comment) = target {
            originalText = comment.content
        } else {
            originalText = ""
        }
        _text = State(initialValue: originalText)
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var hasChanges: Bool { text != originalText }
    private var canSend: Bool { !trimmed.isEmpty && hasChanges && !isSending }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    context
                    MarkdownEditor(text: $text, placeholder: placeholder, minHeight: 200, isFocused: $isFocused)
                }
                .padding()
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasChanges && !trimmed.isEmpty { isConfirmingDiscard = true } else { dismiss() }
                    }
                    .confirmationDialog("Discard what you wrote?", isPresented: $isConfirmingDiscard, titleVisibility: .visible) {
                        Button("Discard", role: .destructive) { dismiss() }
                        Button("Keep writing", role: .cancel) {}
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending {
                        ProgressView()
                    } else {
                        Button(sendTitle) { Task { await send() } }
                            .disabled(!canSend)
                    }
                }
            }
            .interactiveDismissDisabled(hasChanges && !trimmed.isEmpty)
            .alert(
                "Couldn't send",
                isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } }),
                actions: { Button("OK") { error = nil } },
                message: { Text(error ?? "") }
            )
            .onAppear { isFocused = true }
        }
    }

    @ViewBuilder
    private var context: some View {
        switch target {
        case let .replyToPost(post):
            Text(post.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(3)
        case let .replyToComment(comment):
            VStack(alignment: .leading, spacing: 4) {
                Text(comment.creator.shownName).font(.caption.weight(.semibold))
                Text(comment.content)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(6)
            }
            .padding(.leading, 10)
            .overlay(alignment: .leading) {
                Rectangle().fill(.tertiary).frame(width: 3)
            }
        case .edit:
            EmptyView()
        }
    }

    private var title: LocalizedStringKey {
        switch target {
        case .replyToPost: "Add a comment"
        case .replyToComment: "Reply"
        case .edit: "Edit comment"
        }
    }

    private var sendTitle: LocalizedStringKey {
        if case .edit = target { "Save" } else { "Post" }
    }

    private var placeholder: LocalizedStringKey {
        if case .edit = target { "Your comment" } else { "Write a reply. Markdown works." }
    }

    private func send() async {
        guard let client = app.client, canSend else { return }
        isSending = true
        defer { isSending = false }
        do {
            let saved: Comment
            switch target {
            case let .replyToPost(post):
                saved = try await client.createComment(postID: post.id, parentID: nil, content: trimmed)
            case let .replyToComment(parent):
                saved = try await client.createComment(postID: parent.postID, parentID: parent.id, content: trimmed)
            case let .edit(comment):
                saved = try await client.editComment(id: comment.id, content: trimmed)
            }
            onDone(saved)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
