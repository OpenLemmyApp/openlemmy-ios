import SwiftUI
import OpenLemmyKit

/// Banning somebody from the whole instance, or lifting that ban.
struct InstanceBanTarget: Identifiable, Hashable {
    let person: Person
    /// False when this lifts a ban.
    var bans = true

    var id: String { "\(person.id)-\(bans)" }
}

/// Bans somebody from the whole instance, for a while or for good, or lifts the ban.
struct InstanceBanSheet: View {
    let target: InstanceBanTarget
    var onDone: () -> Void = {}

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var length: BanSheet.Length = .week
    @State private var customEnd = Date.now.addingTimeInterval(14 * 86_400)
    @State private var includesContent = false
    @State private var reason = ""
    @State private var isSending = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Person") { Text(verbatim: "u/\(target.person.fullName)") }
                    LabeledContent("Instance") { Text(verbatim: app.activeAccount?.host ?? "") }
                } footer: {
                    if target.bans {
                        Text(target.person.isLocal
                            ? "They can't sign in, post, comment or vote on this instance while the ban lasts."
                            : "They can't post, comment or vote in this instance's communities while the ban lasts. Their own instance decides about the rest.")
                    } else {
                        Text("They can use this instance again.")
                    }
                }
                if target.bans {
                    Section {
                        Picker("How long", selection: $length) {
                            ForEach(BanSheet.Length.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        if length == .custom {
                            DatePicker("Ends", selection: $customEnd, in: Date.now.addingTimeInterval(3_600)...)
                        }
                    }
                    Section {
                        Toggle("Remove everything they wrote", isOn: $includesContent)
                    } footer: {
                        Text("Removes all their posts and comments, in every community.")
                    }
                } else if app.client?.canRestoreBannedContent == true {
                    Section {
                        Toggle("Bring back what they wrote", isOn: $includesContent)
                    } footer: {
                        Text("Restores every removed post and comment of theirs, also those removed for other reasons.")
                    }
                }
                Section {
                    TextField("Reason (optional)", text: $reason, axis: .vertical)
                        .lineLimit(2...6)
                } footer: {
                    Text("Everybody can read the reason in the moderation log.")
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle(target.bans ? "Ban from instance" : "Unban from instance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending {
                        ProgressView()
                    } else {
                        Button(target.bans ? "Ban" : "Unban", role: target.bans ? .destructive : nil) { send() }
                    }
                }
            }
            .interactiveDismissDisabled(isSending)
        }
    }

    private func send() {
        guard let client = app.client else { return }
        isSending = true
        error = nil
        let ban = InstanceBan(
            personID: target.person.id, isBanned: target.bans,
            reason: String(reason.trimmingCharacters(in: .whitespacesAndNewlines).prefix(ModerationLimits.reason)),
            expires: target.bans ? length.end(custom: customEnd) : nil, includesContent: includesContent)
        Task {
            defer { isSending = false }
            do {
                try await client.setInstanceBan(ban)
                onDone()
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

/// What a purge deletes, with what the screen says about it.
struct PurgeSubject: Identifiable, Hashable {
    let target: PurgeTarget
    /// The post title, comment text, account or community, as shown in the sheet.
    let preview: String

    var id: PurgeTarget { target }

    static func post(_ post: Post) -> PurgeSubject { PurgeSubject(target: .post(post.id), preview: post.title) }
    static func comment(_ comment: Comment) -> PurgeSubject {
        PurgeSubject(target: .comment(comment.id), preview: comment.content.markdownPreview)
    }
    static func person(_ person: Person) -> PurgeSubject { PurgeSubject(target: .person(person.id), preview: "u/\(person.fullName)") }
    static func community(_ community: Community) -> PurgeSubject {
        PurgeSubject(target: .community(community.id), preview: "c/\(community.fullName)")
    }

    var title: LocalizedStringKey {
        switch target {
        case .person: "Purge account"
        case .community: "Purge community"
        case .post: "Purge post"
        case .comment: "Purge comment"
        }
    }

    var whatGoes: LocalizedStringKey {
        switch target {
        case .person: "The account and everything it posted, commented and uploaded."
        case .community: "The community with all its posts and comments."
        case .post: "The post with all its comments."
        case .comment: "The comment with all its replies."
        }
    }
}

/// Deletes something from the instance's database for good. Removing is the usual tool;
/// this is for what must not stay at all, such as illegal content.
struct PurgeSheet: View {
    let subject: PurgeSubject
    var onDone: () -> Void = {}

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""
    @State private var isConfirming = false
    @State private var isSending = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(verbatim: subject.preview).lineLimit(4)
                } footer: {
                    Text(subject.whatGoes)
                }
                Section {
                    Label("This can't be undone. It is deleted from this instance's database; other instances are told it was removed. To hide something you may want back, remove it instead.",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .font(.subheadline)
                }
                Section {
                    TextField("Reason (optional)", text: $reason, axis: .vertical)
                        .lineLimit(2...6)
                } footer: {
                    Text("Everybody can read the reason in the moderation log.")
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle(subject.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending {
                        ProgressView()
                    } else {
                        Button("Purge", role: .destructive) { isConfirming = true }
                            .confirmationDialog("Delete it for good?", isPresented: $isConfirming, titleVisibility: .visible) {
                                Button("Purge", role: .destructive) { send() }
                                Button("Cancel", role: .cancel) {}
                            } message: {
                                Text("There is no way to bring it back.")
                            }
                    }
                }
            }
            .interactiveDismissDisabled(isSending)
        }
    }

    private func send() {
        guard let client = app.client else { return }
        isSending = true
        error = nil
        let reason = String(reason.trimmingCharacters(in: .whitespacesAndNewlines).prefix(ModerationLimits.reason))
        Task {
            defer { isSending = false }
            do {
                try await client.purge(subject.target, reason: reason)
                onDone()
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

/// Taking a whole community down, or bringing it back.
struct CommunityRemovalTarget: Identifiable, Hashable {
    let community: Community
    /// False when this brings it back.
    var removes = true

    var id: String { "\(community.id)-\(removes)" }
}

/// Removes a community from the instance, or restores it. Unlike a purge this keeps
/// everything, so it can be taken back.
struct RemoveCommunitySheet: View {
    let target: CommunityRemovalTarget
    var onDone: () -> Void = {}

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""
    @State private var isSending = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Community") { Text(verbatim: "c/\(target.community.fullName)") }
                } footer: {
                    Text(target.removes
                        ? "It disappears for everybody but admins, and nobody can post in it. Its posts and comments are kept, so you can restore it later."
                        : "It shows up again, with its posts and comments.")
                }
                Section {
                    TextField("Reason (optional)", text: $reason, axis: .vertical)
                        .lineLimit(2...6)
                } footer: {
                    Text("Everybody can read the reason in the moderation log.")
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle(target.removes ? "Remove community" : "Restore community")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending {
                        ProgressView()
                    } else {
                        Button(target.removes ? "Remove" : "Restore", role: target.removes ? .destructive : nil) { send() }
                    }
                }
            }
            .interactiveDismissDisabled(isSending)
        }
    }

    private func send() {
        guard let client = app.client else { return }
        isSending = true
        error = nil
        let reason = String(reason.trimmingCharacters(in: .whitespacesAndNewlines).prefix(ModerationLimits.reason))
        Task {
            defer { isSending = false }
            do {
                try await client.remove(communityID: target.community.id, target.removes, reason: reason)
                onDone()
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
