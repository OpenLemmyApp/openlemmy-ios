import SwiftUI
import UIKit
import OpenLemmyKit

/// Invite links you made: share, delete, make new ones. Lemmy 1.0 and later.
struct InvitesView: View {
    @Environment(AppModel.self) private var app
    @State private var invites: [Invite]?
    @State private var loadError: String?
    @State private var error: String?
    @State private var isCreating = false
    @State private var deleting: Invite?
    @State private var busy: Set<String> = []

    private var host: String { app.client?.host ?? "" }
    private var needsInvites: Bool { app.instance?.registrationMode == .requireInvitation }

    var body: some View {
        List {
            if let invites {
                Section {
                    Button { isCreating = true } label: { Label("New invite", systemImage: "plus") }
                } footer: {
                    if needsInvites {
                        Text("\(host) takes new accounts by invite only. Anyone who has a link can use it, and the instance remembers who invited whom.")
                    } else {
                        Text("\(host) doesn't ask for an invite at the moment, so people can use its usual sign-up. Links you make here count only if it starts asking.")
                    }
                }
                if !invites.isEmpty {
                    Section("Your invites") {
                        ForEach(invites) { row($0) }
                    }
                }
            } else if let loadError {
                ContentUnavailableView {
                    Label("Couldn't load your invites", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(loadError)
                } actions: {
                    Button("Try again") { Task { await load() } }
                }
            }
        }
        .overlay { if invites == nil && loadError == nil { ProgressView() } }
        .navigationTitle("Invites")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $isCreating) {
            NewInviteView { invites?.insert($0, at: 0) }
        }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private func row(_ invite: Invite) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: invite.token).font(.body.monospaced())
                Group {
                    if let max = invite.maxUses {
                        Text("Used \(invite.uses) of \(max)")
                    } else {
                        Text("Used \(invite.uses), no limit")
                    }
                    if let expires = invite.expires {
                        if invite.isExpired() {
                            Text("Expired").foregroundStyle(.red)
                        } else {
                            Text("Works until \(expires.formatted(date: .abbreviated, time: .shortened))")
                        }
                    } else {
                        Text("Doesn't expire")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if busy.contains(invite.token) {
                ProgressView()
            } else {
                if !invite.isExpired(), let link = invite.link(host: host) {
                    ShareLink(item: link) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("Share invite")
                }
                Button { deleting = invite } label: { Image(systemName: "trash").foregroundStyle(.red) }
                    .accessibilityLabel("Delete invite")
                    .confirmationDialog(
                        "Delete this invite?",
                        isPresented: Binding(get: { deleting == invite }, set: { if !$0 { deleting = nil } }),
                        titleVisibility: .visible
                    ) {
                        Button("Delete", role: .destructive) { revoke(invite) }
                    } message: {
                        Text("Its link stops working. Accounts already made with it stay.")
                    }
            }
        }
        .buttonStyle(.borderless)
    }

    private func load() async {
        guard let client = app.client else { return }
        loadError = nil
        do {
            var all: [Invite] = [], cursor: String?
            // An ordinary account has a handful; an admin can have many more.
            for _ in 0..<20 {
                let page = try await client.invites(cursor: cursor)
                all += page.items.filter { new in !all.contains { $0.id == new.id } }
                cursor = page.nextCursor
                if cursor == nil { break }
            }
            invites = all.sorted { $0.created > $1.created }
        } catch {
            guard !Task.isCancelled else { return }
            if invites == nil { loadError = error.localizedDescription } else { self.error = error.localizedDescription }
        }
    }

    private func revoke(_ invite: Invite) {
        guard let client = app.client else { return }
        busy.insert(invite.token)
        Task {
            defer { busy.remove(invite.token) }
            do {
                try await client.revokeInvite(invite.token)
                invites?.removeAll { $0.id == invite.id }
            } catch {
                self.error = error.localizedDescription
                await load()
            }
        }
    }
}

private struct NewInviteView: View {
    let onCreated: (Invite) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    // One person, one week: a link that gets around can then do little harm.
    @State private var maxUses = 1
    @State private var days = 7
    @State private var isSaving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("People who can use it", selection: $maxUses) {
                        ForEach([1, 5, 10, 25], id: \.self) { Text("\($0)").tag($0) }
                        Text("No limit").tag(0)
                    }
                    Picker("Works for", selection: $days) {
                        Text("1 day").tag(1)
                        Text("1 week").tag(7)
                        Text("1 month").tag(30)
                        Text("Until deleted").tag(0)
                    }
                } footer: {
                    Text("Anyone who gets the link can use it.")
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle("New invite")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving { ProgressView() } else { Button("Create", action: create) }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func create() {
        guard let client = app.client else { return }
        isSaving = true
        error = nil
        Task {
            defer { isSaving = false }
            do {
                onCreated(try await client.createInvite(
                    maxUses: maxUses == 0 ? nil : maxUses,
                    expires: days == 0 ? nil : Date.now.addingTimeInterval(Double(days) * 86_400)))
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
