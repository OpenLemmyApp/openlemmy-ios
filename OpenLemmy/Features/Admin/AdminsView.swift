import SwiftUI
import OpenLemmyKit

/// The instance's admins.
struct AdminsView: View {
    @Environment(AppModel.self) private var app
    @State private var admins: [Person] = []
    @State private var isLoading = true
    @State private var removing: Person?
    @State private var error: String?

    var body: some View {
        List {
            Section {
                ForEach(admins) { admin in
                    NavigationLink(value: HomeRoute.person(admin)) {
                        HStack(spacing: 10) {
                            PersonAvatarView(person: admin, size: 36)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(admin.shownName)
                                Text(verbatim: "u/\(admin.fullName)").font(.caption).foregroundStyle(.secondary)
                            }
                            if app.isMe(admin) {
                                Spacer()
                                Text("You").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .swipeActions {
                        if admins.count > 1 {
                            Button(app.isMe(admin) ? "Step down" : "Remove", systemImage: "person.badge.minus") { removing = admin }
                                .tint(.red)
                        }
                    }
                }
            } footer: {
                Text("To make somebody an admin, open their profile. Only people with an account here can be admins.")
            }
        }
        .overlay { if isLoading && admins.isEmpty { ProgressView() } }
        .navigationTitle("Admins")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
        .confirmationDialog(
            removing.map { app.isMe($0) ? String(localized: "Stop being an admin?") : String(localized: "Remove u/\($0.name) as admin?") } ?? "",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible, presenting: removing
        ) { person in
            Button(app.isMe(person) ? "Step down" : "Remove admin", role: .destructive) { remove(person) }
        } message: { person in
            Text(app.isMe(person)
                 ? "You lose the admin tools right away. Another admin has to make you one again."
                 : "They keep their account, without the admin tools.")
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
            admins = try await client.admins()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func remove(_ person: Person) {
        guard let client = app.client else { return }
        Task {
            do {
                try await client.setAdmin(personID: person.id, false)
                if app.isMe(person) {
                    await app.refreshSession()
                } else {
                    await load()
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
