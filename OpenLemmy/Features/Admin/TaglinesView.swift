import SwiftUI
import OpenLemmyKit

/// Short lines the front page of Lemmy's web interface shows at random.
struct TaglinesView: View {
    @Environment(AppModel.self) private var app
    @State private var taglines: [Tagline] = []
    @State private var isLoading = true
    @State private var editing: TaglineEdit?
    @State private var error: String?

    var body: some View {
        List {
            Section {
                ForEach(taglines) { tagline in
                    Button { editing = TaglineEdit(tagline: tagline) } label: {
                        Text(tagline.content).foregroundStyle(Color.primary)
                    }
                    .swipeActions {
                        Button("Delete", systemImage: "trash", role: .destructive) { delete(tagline) }
                    }
                    .contextMenu {
                        Button("Edit…", systemImage: "pencil") { editing = TaglineEdit(tagline: tagline) }
                        Button("Delete", systemImage: "trash", role: .destructive) { delete(tagline) }
                    }
                }
            } footer: {
                Text("Lemmy's web interface shows one of these at random on the front page.")
            }
        }
        .overlay {
            if isLoading && taglines.isEmpty {
                ProgressView()
            } else if taglines.isEmpty {
                ContentUnavailableView("No taglines", systemImage: "text.quote", description: Text("Add a few short lines to greet people."))
            }
        }
        .navigationTitle("Taglines")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Add tagline", systemImage: "plus") { editing = TaglineEdit(tagline: nil) }
        }
        .refreshable { await load() }
        .task { await load() }
        .sheet(item: $editing) { edit in
            TaglineSheet(tagline: edit.tagline) { Task { await load() } }
        }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private func load() async {
        guard let client = app.client else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            taglines = try await client.taglines()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func delete(_ tagline: Tagline) {
        guard let client = app.client else { return }
        Task {
            do {
                try await client.deleteTagline(id: tagline.id)
                await load()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

private struct TaglineEdit: Identifiable {
    let tagline: Tagline?
    let id = UUID()
}

private struct TaglineSheet: View {
    let tagline: Tagline?
    let onDone: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var isSending = false
    @State private var error: String?
    @FocusState private var isFocused: Bool

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Tagline", text: $text, axis: .vertical)
                        .lineLimit(2...6)
                        .focused($isFocused)
                        .onAppear { isFocused = true }
                } footer: {
                    Text("Markdown works here.")
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle(tagline == nil ? "New tagline" : "Edit tagline")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending {
                        ProgressView()
                    } else {
                        Button(tagline == nil ? "Add" : "Save") { send() }
                            .disabled(trimmed.isEmpty || trimmed == tagline?.content)
                    }
                }
            }
            .interactiveDismissDisabled(isSending)
        }
        .onAppear { if text.isEmpty { text = tagline?.content ?? "" } }
    }

    private func send() {
        guard let client = app.client else { return }
        isSending = true
        error = nil
        Task {
            defer { isSending = false }
            do {
                if let tagline {
                    try await client.editTagline(id: tagline.id, content: trimmed)
                } else {
                    try await client.addTagline(trimmed)
                }
                onDone()
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
