import SwiftUI
import OpenLemmyKit

/// Something you can report to moderators.
enum ReportTarget: Identifiable {
    case post(Post)
    case comment(Comment)
    case message(PrivateMessage)
    /// A whole community, to its instance's admins (Lemmy 1.0 and later).
    case community(Community)

    var id: String {
        switch self {
        case let .post(post): "post-\(post.id)"
        case let .comment(comment): "comment-\(comment.id)"
        case let .message(message): "message-\(message.id)"
        case let .community(community): "community-\(community.id)"
        }
    }
}

/// Why something breaks the rules. The English text is what moderators read.
enum ReportReason: CaseIterable, Identifiable {
    case spam, harassment, hate, violence, selfHarm, minors, sexual, illegal, rules, other

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .spam: "Spam"
        case .harassment: "Harassment or bullying"
        case .hate: "Hate speech"
        case .violence: "Violence or threats"
        case .selfHarm: "Self-harm or suicide"
        case .minors: "Endangers children"
        case .sexual: "Sexual content without consent"
        case .illegal: "Illegal content"
        case .rules: "Breaks the community's rules"
        case .other: "Something else"
        }
    }

    /// Sent to the server as is, so every moderator can read it.
    var reportText: String {
        switch self {
        case .spam: "Spam"
        case .harassment: "Harassment or bullying"
        case .hate: "Hate speech"
        case .violence: "Violence or threats"
        case .selfHarm: "Self-harm or suicide"
        case .minors: "Endangers children"
        case .sexual: "Sexual content without consent"
        case .illegal: "Illegal content"
        case .rules: "Breaks the community's rules"
        case .other: "Other"
        }
    }
}

/// Pick a reason, add details if you like, and send the report.
struct ReportSheet: View {
    static let detailsLimit = 500

    let target: ReportTarget

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var reason: ReportReason?
    @State private var details = ""
    @State private var isSending = false
    @State private var error: String?
    @State private var isSent = false

    private var title: LocalizedStringKey {
        switch target {
        case .post: "Report post"
        case .comment: "Report comment"
        case .message: "Report message"
        case .community: "Report community"
        }
    }

    private var isCommunity: Bool {
        if case .community = target { return true }
        return false
    }

    /// A community is not measured against its own rules.
    private var reasons: [ReportReason] {
        if case .community = target { return ReportReason.allCases.filter { $0 != .rules } }
        return ReportReason.allCases
    }

    private var trimmedDetails: String { details.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// What moderators see: the reason, then your words.
    var reportText: String? {
        guard let reason else { return nil }
        return trimmedDetails.isEmpty ? reason.reportText : "\(reason.reportText): \(trimmedDetails)"
    }

    var body: some View {
        NavigationStack {
            Group {
                if isSent {
                    ContentUnavailableView {
                        Label("Report sent", systemImage: "checkmark.circle")
                    } description: {
                        Text(isCommunity ? LocalizedStringKey("Thank you. Admins will review it.") : "Thank you. Moderators will review it.")
                    }
                } else {
                    form
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isSent {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                } else {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        if isSending {
                            ProgressView()
                        } else {
                            Button("Send") { Task { await send() } }
                                .disabled(reason == nil)
                        }
                    }
                }
            }
            .alert("Couldn't send the report", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: {
                Text(error ?? "")
            }
        }
        .interactiveDismissDisabled(isSending)
    }

    private var form: some View {
        Form {
            Section {
                ForEach(reasons) { option in
                    Button {
                        reason = option
                    } label: {
                        HStack {
                            Text(option.title)
                            Spacer()
                            if reason == option {
                                Image(systemName: "checkmark")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .tint(.primary)
                    .accessibilityAddTraits(reason == option ? .isSelected : [])
                }
            } header: {
                Text("What's wrong with it?")
            }

            Section {
                TextField("Add details (optional)", text: $details, axis: .vertical)
                    .lineLimit(3...6)
                    .onChange(of: details) { _, new in
                        if new.count > Self.detailsLimit { details = String(new.prefix(Self.detailsLimit)) }
                    }
            }

            // A plain row rather than a section footer: opened from a feed row, footers
            // came out as white rows.
            Group {
                switch target {
                case .message:
                    Text("Reports of messages go to the admins of the instances involved.")
                case .community:
                    Text("Reports of communities go to the admins of your instance and of the instance the community is on, not to its moderators.")
                default:
                    Text("Reports go to the moderators of the community and the admins of the instances involved.")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
        }
    }

    private func send() async {
        guard let text = reportText, let client = app.client else { return }
        isSending = true
        defer { isSending = false }
        do {
            switch target {
            case let .post(post): try await client.report(postID: post.id, reason: text)
            case let .comment(comment): try await client.report(commentID: comment.id, reason: text)
            case let .message(message): try await client.report(messageID: message.id, reason: text)
            case let .community(community): try await client.report(communityID: community.id, reason: text)
            }
            withAnimation { isSent = true }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Who or what to block, asked about before it happens.
enum BlockTarget: Identifiable {
    case person(Person)
    case community(Community)
    case instance(BlockedInstance)

    var id: String {
        switch self {
        case let .person(person): "person-\(person.id)"
        case let .community(community): "community-\(community.id)"
        case let .instance(instance): "instance-\(instance.id)"
        }
    }

    var question: String {
        switch self {
        case let .person(person): String(localized: "Block u/\(person.name)?")
        case let .community(community): String(localized: "Block c/\(community.name)?")
        case let .instance(instance): String(localized: "Block all of \(instance.host)?")
        }
    }

    var explanation: LocalizedStringKey {
        switch self {
        case .person: "You won't see their posts or comments any more."
        case .community: "You won't see posts from this community any more."
        case let .instance(instance):
            instance.hidesPeople
                ? "You won't see posts and comments from its communities or its people. Communities you joined there still show."
                : "You won't see its communities, not even the ones you joined, or private messages from its people. What its people write in other communities still shows: this Lemmy version can't hide that."
        }
    }
}

extension View {
    /// Asks before blocking, then blocks and reports a failure.
    func blockConfirmation(_ target: Binding<BlockTarget?>, app: AppModel, onError: @escaping (String) -> Void) -> some View {
        confirmationDialog(
            target.wrappedValue?.question ?? "",
            isPresented: Binding(get: { target.wrappedValue != nil }, set: { if !$0 { target.wrappedValue = nil } }),
            titleVisibility: .visible,
            presenting: target.wrappedValue
        ) { request in
            Button("Block", role: .destructive) {
                Task {
                    do {
                        switch request {
                        case let .person(person): try await app.block(person)
                        case let .community(community): try await app.block(community)
                        case let .instance(instance): try await app.block(instance)
                        }
                    } catch {
                        onError(error.localizedDescription)
                    }
                }
            }
        } message: { request in
            Text(request.explanation)
        }
    }
}
