import SwiftUI
import OpenLemmyKit

/// What people reported in the communities you moderate, or in one of them.
struct ReportsView: View {
    let community: Community?

    @Environment(AppModel.self) private var app
    @Environment(HomeModel.self) private var home
    @Environment(\.openRoute) private var openRoute
    @State private var waitingOnly = true
    @State private var model = PagedListModel<Report> { _, _ in Page(items: [], nextCursor: nil) }
    @State private var working: Set<String> = []
    @State private var error: String?

    var body: some View {
        List {
            HStack {
                Menu {
                    Picker("Show", selection: $waitingOnly) {
                        Text("Waiting").tag(true)
                        Text("All reports").tag(false)
                    }
                } label: {
                    MenuChip(
                        title: waitingOnly ? String(localized: "Waiting") : String(localized: "All reports"),
                        systemImage: "line.3.horizontal.decrease")
                }
                Spacer()
            }
            .buttonStyle(.borderless)
            .tint(.primary)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)

            ForEach(model.items) { report in
                ReportRow(
                    report: report, showsCommunity: community == nil, isWorking: working.contains(report.id),
                    onOpen: { open(report) }, onResolve: { resolve(report) })
                .task { await model.loadMoreIfNeeded(current: report, using: app.client) }
                .swipeActions {
                    Button(report.isResolved ? "Reopen" : "Resolve",
                           systemImage: report.isResolved ? "arrow.uturn.backward" : "checkmark") { resolve(report) }
                        .tint(report.isResolved ? .orange : .green)
                }
            }

            PagedListFooter(
                model: model, emptyTitle: waitingOnly ? "Nothing waiting" : "No reports", emptyImage: "flag",
                emptyMessage: waitingOnly ? "New reports show up here." : nil)
        }
        .listStyle(.plain)
        .rowSheets()
        .navigationTitle(community.map { "Reports: c/\($0.name)" } ?? String(localized: "Reports"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await reload() }
        .task(id: waitingOnly) { [waitingOnly] in
            model.loader = { [id = community?.id] client, cursor in
                try await client.reports(communityID: id, unresolvedOnly: waitingOnly, cursor: cursor)
            }
            await reload()
        }
        .onChange(of: home.updatedPost) { _, post in
            guard let post else { return }
            for report in model.items {
                if case let .post(old) = report.subject, old.id == post.id { apply(.post(post), to: report) }
            }
        }
        .onChange(of: home.updatedComment) { _, comment in
            guard let comment else { return }
            for report in model.items {
                if case let .comment(old) = report.subject, old.id == comment.id { apply(.comment(comment), to: report) }
            }
        }
        .onChange(of: home.updatedBan) { _, ban in
            guard let ban else { return }
            for var report in model.items where report.community.id == ban.communityID && report.author.id == ban.personID {
                switch report.subject {
                case var .post(post):
                    post.creator.isBannedFromCommunity = ban.isBanned
                    report.subject = .post(post)
                case var .comment(comment):
                    comment.creator.isBannedFromCommunity = ban.isBanned
                    report.subject = .comment(comment)
                }
                model.replace(report)
            }
        }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private func reload() async {
        await model.reload(using: app.client)
        await app.refreshReportCount()
    }

    /// Lemmy settles the reports about something when it is removed or restored.
    private func apply(_ subject: Report.Subject, to report: Report) {
        var changed = report
        changed.subject = subject
        if changed.isRemoved != report.isRemoved { changed.isResolved = true }
        model.replace(changed)
    }

    private func open(_ report: Report) {
        switch report.subject {
        case let .post(post): openRoute(.postID(post.id))
        case let .comment(comment): openRoute(.commentThread(comment))
        }
    }

    private func resolve(_ report: Report) {
        guard let client = app.client, working.insert(report.id).inserted else { return }
        Task {
            defer { working.remove(report.id) }
            do {
                try await client.resolve(report, !report.isResolved)
                var changed = model.items.first { $0.id == report.id } ?? report
                changed.isResolved = !report.isResolved
                // Kept in the list, so a mistake can be taken back.
                changed.resolver = changed.isResolved ? app.me?.person : nil
                model.replace(changed)
                await app.refreshReportCount()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

private struct ReportRow: View {
    let report: Report
    let showsCommunity: Bool
    let isWorking: Bool
    let onOpen: () -> Void
    let onResolve: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.presentRowSheet) private var presentRowSheet
    @Environment(\.openRoute) private var openRoute
    @State private var showsOriginal = false

    private var removal: RemovalTarget {
        switch report.subject {
        case let .post(post): .post(post)
        case let .comment(comment): .comment(comment)
        }
    }

    private var isDeleted: Bool {
        switch report.subject {
        case let .post(post): post.isDeleted
        case let .comment(comment): comment.isDeleted
        }
    }

    private var removalTitle: LocalizedStringKey {
        switch report.subject {
        case .post: report.isRemoved ? "Restore post…" : "Remove post…"
        case .comment: report.isRemoved ? "Restore comment…" : "Remove comment…"
        }
    }

    private var text: String {
        switch report.subject {
        case let .post(post): post.title
        case let .comment(comment): comment.content.markdownPreview
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Image(systemName: "flag.fill").font(.caption).accessibilityHidden(true)
                            Text(report.reason).lineLimit(5)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(report.isResolved ? Color.secondary : .red)
                        Spacer()
                        Text(report.published.shortAge).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(verbatim: "\(kind) · u/\(report.author.fullName)\(showsCommunity ? " · c/\(report.community.name)" : "")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    if isDeleted {
                        Text("Deleted by its author").font(.subheadline).italic().foregroundStyle(.secondary)
                    } else if !text.isEmpty {
                        Text(text).font(.subheadline).lineLimit(5)
                    }
                    Text("Reported by \(report.reporter.fullName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if report.wasEdited {
                Button(showsOriginal ? "Hide the reported version" : "Changed since the report. Show what was reported") {
                    withAnimation(.snappy) { showsOriginal.toggle() }
                }
                .font(.caption.weight(.medium))
                .buttonStyle(.borderless)
                if showsOriginal {
                    Text(verbatim: report.originalText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }

            HStack(spacing: 8) {
                if report.isRemoved { flag("Removed", .red) }
                if report.author.isBannedFromCommunity { flag("Banned", .red) }
                if report.isResolved { flag("Resolved", .green) }
                Spacer()
                if isWorking {
                    ProgressView().controlSize(.small)
                } else {
                    Button(report.isResolved ? "Reopen" : "Resolve", action: onResolve)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                Menu {
                    Button(removalTitle,
                           systemImage: report.isRemoved ? "arrow.uturn.backward" : "trash",
                           role: report.isRemoved ? nil : .destructive) { presentRowSheet?(.remove(removal)) }
                    if !app.isMe(report.author) {
                        BanButton(person: report.author, community: report.community) { presentRowSheet?(.ban($0)) }
                    }
                    Divider()
                    Button("Open u/\(report.author.name)", systemImage: "person") { openRoute(.person(report.author)) }
                    Button("Open reporter's profile", systemImage: "person.wave.2") { openRoute(.person(report.reporter)) }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 36, height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .tint(.secondary)
                .accessibilityLabel("More actions")
            }
        }
        .padding(.vertical, 6)
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }

    private var kind: String {
        switch report.subject {
        case .post: String(localized: "Post")
        case .comment: String(localized: "Comment")
        }
    }

    private func flag(_ text: LocalizedStringKey, _ color: Color) -> some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(color)
            .background(color.opacity(0.15), in: Capsule())
    }
}

/// "Ban from community…" in a menu, or "Unban…" for somebody who is banned.
struct BanButton: View {
    let person: Person
    let community: Community
    let onPick: (BanTarget) -> Void

    var body: some View {
        if person.isBannedFromCommunity {
            Button("Unban u/\(person.name)…", systemImage: "person.crop.circle.badge.checkmark") {
                onPick(BanTarget(person: person, community: community, bans: false))
            }
        } else {
            Button("Ban u/\(person.name)…", systemImage: "person.crop.circle.badge.xmark", role: .destructive) {
                onPick(BanTarget(person: person, community: community))
            }
        }
    }
}
