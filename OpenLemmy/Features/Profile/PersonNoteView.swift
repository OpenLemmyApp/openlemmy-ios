import SwiftUI
import OpenLemmyKit

/// Whose note is being written, and what it says now.
struct PersonNoteTarget: Identifiable {
    let person: Person
    var id: Int { person.id }
}

/// Write, change or delete your private note about somebody.
struct PersonNoteEditor: View {
    let target: PersonNoteTarget
    /// Called with the note as the instance saved it, nil when it was deleted.
    let onSaved: (String?) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var isSaving = false
    @State private var error: String?
    @FocusState private var focused: Bool

    init(target: PersonNoteTarget, onSaved: @escaping (String?) -> Void) {
        self.target = target
        self.onSaved = onSaved
        _text = State(initialValue: target.person.note ?? "")
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSave: Bool {
        trimmed != (target.person.note ?? "") && trimmed.count <= PersonNote.maxLength && !isSaving
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Note", text: $text, axis: .vertical)
                        .lineLimit(4...12)
                        .focused($focused)
                } header: {
                    // Verbatim, so the address is not turned into an email link.
                    Text(verbatim: "u/\(target.person.fullName)").textCase(nil)
                } footer: {
                    if trimmed.count > PersonNote.maxLength {
                        Text("A note can be at most \(PersonNote.maxLength) characters.").foregroundStyle(.red)
                    } else {
                        Text("Other people don't see this note. It is kept on your instance, so its admins could read it.")
                    }
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
                if target.person.note != nil {
                    Section {
                        Button("Delete note", role: .destructive) { save("") }.disabled(isSaving)
                    }
                }
            }
            .navigationTitle("Private note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving { ProgressView() } else { Button("Save") { save(trimmed) }.disabled(!canSave) }
                }
            }
            .interactiveDismissDisabled(canSave)
            .onAppear { focused = target.person.note == nil }
        }
        .presentationDetents([.medium, .large])
    }

    private func save(_ note: String) {
        guard let client = app.client else { return }
        isSaving = true
        error = nil
        Task {
            defer { isSaving = false }
            do {
                onSaved(try await client.setNote(note, personID: target.person.id))
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

/// Shows beside a name that you have a note about this person; their profile has the text.
struct NoteMark: View {
    let person: Person

    var body: some View {
        if person.note != nil {
            Image(systemName: "note.text")
                .foregroundStyle(.secondary)
                .accessibilityLabel("You have a note about this person")
        }
    }
}
