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
    @State private var reloads = 0
    @State private var error: String?

    private var isMe: Bool { app.isMe(person) }

    var body: some View {
        ProfileView(personID: person.id, isMe: isMe, person: person) { model in
            HStack {
                GlassIconButton("Back", systemImage: "chevron.left") { dismiss() }
                Spacer()
                if !isMe {
                    GlassIconButton("Message", systemImage: "envelope") {
                        if app.requireSignIn() { openRoute(.conversation(person)) }
                    }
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
                            Divider()
                        }
                        // Not where blocking the instance would leave this person visible.
                        if let instance = app.blockableInstance(id: person.instanceID, host: person.host), instance.hidesPeople {
                            Button("Block \(instance.host)", systemImage: "server.rack", role: .destructive) {
                                if app.requireSignIn() { blocking = .instance(instance) }
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 44, height: 44)
                    }
                    .glassBackground(in: Circle())
                    .tint(.primary)
                    .accessibilityLabel("More")
                }
                if let link = person.actorID {
                    ShareLink(item: link) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 44, height: 44)
                    }
                    .glassBackground(in: Circle())
                    .tint(.primary)
                    .accessibilityLabel("Share profile")
                }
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
        .alert("Something went wrong", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private func unblock() {
        Task {
            do { try await app.unblock(person) } catch { self.error = error.localizedDescription }
        }
    }
}
