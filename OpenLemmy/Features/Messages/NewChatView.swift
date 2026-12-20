import SwiftUI
import OpenLemmyKit

/// Picks who to write to: people you already chat with, or anyone found by name.
struct NewChatView: View {
    let onPick: (Person) -> Void

    @Environment(AppModel.self) private var app
    @Environment(ChatsModel.self) private var chats
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var found: [Person] = []
    @State private var isSearching = false
    @State private var error: String?

    private var recent: [Person] {
        chats.sorted(chats.conversations(me: app.me?.person.id ?? -1))
            .filter { chats.isVisible($0.id) }
            .prefix(20)
            .map(\.person)
    }

    var body: some View {
        NavigationStack {
            List {
                if query.trimmingCharacters(in: .whitespaces).count < 2 {
                    if !recent.isEmpty {
                        Section("Recent") {
                            ForEach(recent) { personRow($0) }
                        }
                    }
                } else if isSearching && found.isEmpty {
                    HStack { Spacer(); ProgressView(); Spacer() }.listRowSeparator(.hidden)
                } else if let error {
                    ContentUnavailableView("Couldn't search", systemImage: "exclamationmark.triangle", description: Text(error))
                } else if found.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    Section {
                        ForEach(found) { personRow($0) }
                    } footer: {
                        Text("To write to someone on another instance, search name@instance.")
                    }
                }
            }
            .listStyle(.plain)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name or name@instance")
            .navigationTitle("New message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task(id: query) { await search() }
        }
        .plainSheet()
    }

    private func personRow(_ person: Person) -> some View {
        Button { onPick(person) } label: {
            HStack(spacing: 12) {
                PersonAvatarView(person: person, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(person.shownName).lineLimit(1)
                    Text(person.fullName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(app.isMe(person))
    }

    private func search() async {
        let term = query.trimmingCharacters(in: .whitespaces)
        guard term.count >= 2, let client = app.client else { found = []; return }
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        isSearching = true
        defer { isSearching = false }
        do {
            let people = try await client.searchPeople(term, limit: 30)
            guard !Task.isCancelled else { return }
            found = people
            error = nil
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }
}
