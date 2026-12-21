import SwiftUI
import OpenLemmyKit

/// Someone else's profile, opened from a post or comment.
struct PersonProfileView: View {
    let person: Person
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openRoute) private var openRoute
    @State private var blocking: BlockTarget?
    @State private var instanceBan: InstanceBanTarget?
    @State private var purging: PurgeSubject?
    /// True to make them an admin, false to take that away.
    @State private var changingAdmin: Bool?
    @State private var reloads = 0
    @State private var error: String?

    private var isMe: Bool { app.isMe(person) }

    var body: some View {
        ProfileView(personID: person.id, isMe: isMe, person: person) { model in
            HStack {
                GlassIconButton("Back", systemImage: "chevron.left") { dismiss() }
                Spacer()
                // One bubble, like a community's: search, message, share, more.
                HStack(spacing: 0) {
                    Button {
                        openRoute(.personSearch(person))
                    } label: {
                        barIcon("magnifyingglass")
                    }
                    .accessibilityLabel("Search u/\(person.name)")

                    if !isMe {
                        Button {
                            if app.requireSignIn() { openRoute(.conversation(person)) }
                        } label: {
                            barIcon("paperplane")
                        }
                        .accessibilityLabel("Message")
                    }

                    if let link = person.actorID {
                        ShareLink(item: link) { barIcon("square.and.arrow.up") }
                            .accessibilityLabel("Share profile")
                    }

                    if !isMe {
                        Menu {
                            if app.client?.hasPersonNotes == true, app.activeAccount?.isGuest == false {
                                Button(model.profile?.person.note == nil ? "Add a private note" : "Edit private note",
                                       systemImage: "note.text", action: model.editNote)
                                    .disabled(model.profile == nil)
                            }
                            if app.isBlocked(person) {
                                Button("Unblock u/\(person.name)", systemImage: "person.badge.plus") { unblock() }
                            } else {
                                Button("Block u/\(person.name)", systemImage: "person.slash", role: .destructive) {
                                    if app.requireSignIn() { blocking = .person(person) }
                                }
                            }
                            if app.isAdmin {
                                Divider()
                                if model.profile?.isBanned == true {
                                    Button("Unban from instance…", systemImage: "person.fill.checkmark") {
                                        instanceBan = InstanceBanTarget(person: person, bans: false)
                                    }
                                } else {
                                    Button("Ban from instance…", systemImage: "person.fill.xmark", role: .destructive) {
                                        instanceBan = InstanceBanTarget(person: person)
                                    }
                                }
                                Button("Purge account…", systemImage: "trash.slash", role: .destructive) { purging = .person(person) }
                                // Only people with an account here can be admins.
                                if let profile = model.profile, profile.person.isLocal, profile.person.host == app.activeAccount?.host {
                                    if profile.person.isAdmin {
                                        Button("Remove as admin…", systemImage: "person.badge.minus") { changingAdmin = false }
                                    } else {
                                        Button("Make admin…", systemImage: "person.badge.shield.checkmark") { changingAdmin = true }
                                    }
                                }
                                Divider()
                            }
                            // Not where blocking the instance would leave this person visible.
                            if let instance = app.blockableInstance(id: person.instanceID, host: person.host), instance.hidesPeople {
                                Button("Block \(instance.host)", systemImage: "server.rack", role: .destructive) {
                                    if app.requireSignIn() { blocking = .instance(instance) }
                                }
                            }
                        } label: {
                            barIcon("ellipsis")
                        }
                        .accessibilityLabel("More")
                    }
                }
                .padding(.horizontal, 4)
                .glassBackground(in: Capsule())
                .tint(.primary)
            }
        }
        .id(reloads)
        .sheet(item: $instanceBan) { target in
            InstanceBanSheet(target: target) { reloads += 1 }
        }
        .sheet(item: $purging) { subject in
            PurgeSheet(subject: subject) { dismiss() }
        }
        .blockConfirmation($blocking, app: app) { error = $0 }
        .confirmationDialog(
            changingAdmin == true ? "Make u/\(person.name) an admin?" : "Remove u/\(person.name) as admin?",
            isPresented: Binding(get: { changingAdmin != nil }, set: { if !$0 { changingAdmin = nil } }),
            titleVisibility: .visible
        ) {
            if let adds = changingAdmin {
                Button(adds ? "Make admin" : "Remove admin", role: adds ? nil : .destructive) { setAdmin(adds) }
            }
        } message: {
            Text(changingAdmin == true
                 ? "They can change the instance's settings, ban anyone, delete anything for good, and make or remove other admins."
                 : "They keep their account, without the admin tools.")
        }
        .alert("Something went wrong", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private func barIcon(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: 42, height: 44)
            .contentShape(Rectangle())
    }

    private func setAdmin(_ added: Bool) {
        guard let client = app.client else { return }
        Task {
            do {
                try await client.setAdmin(personID: person.id, added)
                reloads += 1
            } catch {
                self.error = error.shownMessage
            }
        }
    }

    private func unblock() {
        Task {
            do { try await app.unblock(person) } catch { self.error = error.localizedDescription }
        }
    }
}
