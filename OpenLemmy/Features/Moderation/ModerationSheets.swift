import SwiftUI
import OpenLemmyKit

/// The post or comment a moderator removes, or brings back when it is removed already.
enum RemovalTarget: Identifiable {
    case post(Post)
    case comment(Comment)

    var id: String {
        switch self {
        case let .post(post): "post-\(post.id)"
        case let .comment(comment): "comment-\(comment.id)"
        }
    }

    var isRemoved: Bool {
        switch self {
        case let .post(post): post.isRemoved
        case let .comment(comment): comment.isRemoved
        }
    }

    var author: Person {
        switch self {
        case let .post(post): post.creator
        case let .comment(comment): comment.creator
        }
    }

    var preview: String {
        switch self {
        case let .post(post): post.title
        case let .comment(comment): comment.content.markdownPreview
        }
    }
}

/// Reasons go into the public moderation log.
enum ModerationLimits {
    static let reason = 1000
}

private struct ReasonField: View {
    @Binding var reason: String

    var body: some View {
        Section {
            TextField("Reason (optional)", text: $reason, axis: .vertical)
                .lineLimit(2...6)
                .onChange(of: reason) { _, new in
                    if new.count > ModerationLimits.reason { reason = String(new.prefix(ModerationLimits.reason)) }
                }
        } footer: {
            Text("Everybody can read the reason in the moderation log.")
        }
    }
}

/// Removes a post or comment as a moderator, or brings it back.
struct RemoveSheet: View {
    let target: RemovalTarget

    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""
    @State private var isSending = false
    @State private var error: String?

    private var title: LocalizedStringKey {
        switch target {
        case .post: target.isRemoved ? "Restore post" : "Remove post"
        case .comment: target.isRemoved ? "Restore comment" : "Remove comment"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: "u/\(target.author.fullName)").font(.caption).foregroundStyle(.secondary)
                        if !target.preview.isEmpty { Text(target.preview).font(.subheadline).lineLimit(4) }
                    }
                }
                ReasonField(reason: $reason)
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending {
                        ProgressView()
                    } else {
                        Button(target.isRemoved ? "Restore" : "Remove", role: target.isRemoved ? nil : .destructive) { send() }
                    }
                }
            }
            .interactiveDismissDisabled(isSending)
        }
        .presentationDetents([.medium, .large])
    }

    private func send() {
        guard let client = app.client else { return }
        isSending = true
        error = nil
        let why = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            defer { isSending = false }
            do {
                switch target {
                case let .post(post):
                    home.postChanged(try await client.remove(postID: post.id, !post.isRemoved, reason: why))
                case let .comment(comment):
                    home.commentChanged(try await client.remove(commentID: comment.id, !comment.isRemoved, reason: why))
                }
                dismiss()
                // Removing something also settles the reports about it.
                await app.refreshReportCount()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

/// Who to keep out of which community, or to let back in.
struct BanTarget: Identifiable {
    let person: Person
    let community: Community
    /// False when this lifts a ban.
    var bans = true

    var id: String { "\(person.id)-\(community.id)" }
}

/// Bans somebody from one community, for a while or for good, or lifts the ban.
struct BanSheet: View {
    enum Length: Hashable, CaseIterable {
        case day, threeDays, week, month, custom, forever

        var title: LocalizedStringKey {
            switch self {
            case .day: "1 day"
            case .threeDays: "3 days"
            case .week: "1 week"
            case .month: "1 month"
            case .custom: "Until a date"
            case .forever: "Without an end"
            }
        }

        func end(custom: Date, from now: Date = .now) -> Date? {
            switch self {
            case .day: now.addingTimeInterval(86_400)
            case .threeDays: now.addingTimeInterval(3 * 86_400)
            case .week: now.addingTimeInterval(7 * 86_400)
            case .month: Calendar.current.date(byAdding: .month, value: 1, to: now)
            case .custom: custom
            case .forever: nil
            }
        }
    }

    let target: BanTarget

    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @Environment(\.dismiss) private var dismiss
    @State private var length: Length = .week
    @State private var customEnd = Date.now.addingTimeInterval(14 * 86_400)
    @State private var includesContent = false
    @State private var reason = ""
    @State private var isSending = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // Verbatim, so the addresses are not turned into email links.
                    LabeledContent("Person") { Text(verbatim: "u/\(target.person.fullName)") }
                    LabeledContent("Community") { Text(verbatim: "c/\(target.community.fullName)") }
                } footer: {
                    Text(target.bans
                        ? "They can't post, comment or vote here while the ban lasts, and leave the community. Other communities are not affected."
                        : "They can post, comment and vote here again.")
                }
                if target.bans {
                    Section {
                        Picker("How long", selection: $length) {
                            ForEach(Length.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        if length == .custom {
                            DatePicker("Ends", selection: $customEnd, in: Date.now.addingTimeInterval(3_600)...)
                        }
                    }
                    Section {
                        Toggle("Remove what they wrote here", isOn: $includesContent)
                    } footer: {
                        Text("Removes every post and comment they made in this community.")
                    }
                } else if app.client?.canRestoreBannedContent == true {
                    Section {
                        Toggle("Bring back what they wrote here", isOn: $includesContent)
                    } footer: {
                        Text("Restores every removed post and comment of theirs in this community, also those removed for other reasons.")
                    }
                }
                ReasonField(reason: $reason)
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle(target.bans ? "Ban from community" : "Unban")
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
        let ban = CommunityBan(
            personID: target.person.id, communityID: target.community.id, isBanned: target.bans,
            reason: reason.trimmingCharacters(in: .whitespacesAndNewlines),
            expires: target.bans ? length.end(custom: customEnd) : nil, includesContent: includesContent)
        Task {
            defer { isSending = false }
            do {
                try await client.setBan(ban)
                home.banChanged(ban)
                dismiss()
                await app.refreshReportCount()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
