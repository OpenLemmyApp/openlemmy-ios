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

    /// Where a draft of it is kept. Edits keep none: the comment itself is on the server.
    var draftTarget: SavedDraft.Target? {
        switch self {
        case let .replyToPost(post): .comment(postID: post.id, parentID: nil)
        case let .replyToComment(comment): .comment(postID: comment.postID, parentID: comment.id)
        case .edit: nil
        }
    }

    /// Shown in the list of drafts.
    var draftContext: String {
        switch self {
        case let .replyToPost(post): post.title
        case let .replyToComment(comment): String(comment.content.markdownPreview.prefix(200))
        case .edit: ""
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
    /// The text came back from a draft; shown above the editor.
    @State private var restoredDraft = false
    /// Sent, or thrown away: the draft must not be written again on the way out.
    @State private var isFinished = false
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
                    if restoredDraft {
                        DraftRestoredNote {
                            text = originalText
                            discardDraft(closing: false)
                        }
                    }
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
                    .confirmationDialog(
                        target.draftTarget == nil ? "Discard your changes?" : "Keep this as a draft?",
                        isPresented: $isConfirmingDiscard, titleVisibility: .visible
                    ) {
                        if target.draftTarget != nil {
                            Button("Save draft") { dismiss() }
                        }
                        Button("Discard", role: .destructive) {
                            discardDraft(closing: true)
                            dismiss()
                        }
                        Button("Keep writing", role: .cancel) {}
                    } message: {
                        if target.draftTarget != nil {
                            Text("Drafts stay on this phone. You'll find them here again, or under Settings → Drafts.")
                        }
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
            // A reply is kept as a draft when the sheet is swiped away; an edit would be lost.
            .interactiveDismissDisabled(target.draftTarget == nil && hasChanges && !trimmed.isEmpty)
            .alert(
                "Couldn't send",
                isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } }),
                actions: { Button("OK") { error = nil } },
                message: { Text(error ?? "") }
            )
            .onAppear {
                isFocused = true
                restoreDraft()
            }
            .task(id: text) {
                // Kept while typing, so a crash or a closed app loses at most a second.
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                saveDraft()
            }
            .onDisappear { saveDraft() }
        }
        .plainSheet()
    }

    // MARK: Drafts

    private var accountID: String? { app.activeAccount.flatMap { $0.isGuest ? nil : $0.id } }

    private func restoreDraft() {
        guard text.isEmpty, let accountID, let draftTarget = target.draftTarget,
              let draft = app.drafts.draft(accountID: accountID, target: draftTarget) else { return }
        text = draft.body
        restoredDraft = true
    }

    private func saveDraft() {
        guard !isFinished, let accountID, let draftTarget = target.draftTarget else { return }
        app.drafts.save(SavedDraft(accountID: accountID, target: draftTarget, context: target.draftContext, body: text))
    }

    /// Throws the draft away: when the composer closes, or with "Start over".
    private func discardDraft(closing: Bool) {
        if closing { isFinished = true }
        restoredDraft = false
        guard let accountID, let draftTarget = target.draftTarget else { return }
        app.drafts.remove(accountID: accountID, target: draftTarget)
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
                // Plain, with spoilers closed: the raw text would give away what they hide.
                Text(comment.content.markdownPreview)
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
            isFinished = true
            if let accountID, let draftTarget = target.draftTarget {
                app.drafts.remove(accountID: accountID, target: draftTarget)
            }
            onDone(saved)
            dismiss()
        } catch {
            self.error = error.shownMessage
        }
    }
}
