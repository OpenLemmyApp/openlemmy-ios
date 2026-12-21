import SwiftUI
import OpenLemmyKit

/// Reports only admins see: about private messages, and on Lemmy 1.0 about whole communities.
struct AdminReportsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openRoute) private var openRoute
    @State private var kind: AdminReport.Kind = .messages
    @State private var waitingOnly = true
    @State private var model = PagedListModel<AdminReport> { _, _ in Page(items: [], nextCursor: nil) }
    @State private var working: Set<String> = []
    @State private var banning: InstanceBanTarget?
    @State private var purging: PurgeSubject?
    @State private var removing: CommunityRemovalTarget?
    @State private var error: String?

    private struct Filter: Hashable {
        let kind: AdminReport.Kind
        let waitingOnly: Bool
    }

    var body: some View {
        List {
            VStack(spacing: 10) {
                if app.client?.hasCommunityReports == true {
                    Picker("About", selection: $kind) {
                        Text("Messages").tag(AdminReport.Kind.messages)
                        Text("Communities").tag(AdminReport.Kind.communities)
                    }
                    .pickerStyle(.segmented)
                }
                Picker("Show", selection: $waitingOnly) {
                    Text("Waiting").tag(true)
                    Text("All reports").tag(false)
                }
                .pickerStyle(.segmented)
            }
            .listRowSeparator(.hidden)

            ForEach(model.items) { report in
                row(report)
                    .task { await model.loadMoreIfNeeded(current: report, using: app.client) }
                    .swipeActions {
                        Button(report.isResolved ? "Reopen" : "Resolve",
                               systemImage: report.isResolved ? "arrow.uturn.backward" : "checkmark") { resolve(report) }
                            .tint(report.isResolved ? .orange : .green)
                    }
            }

            PagedListFooter(
                model: model, emptyTitle: waitingOnly ? "Nothing waiting" : "No reports", emptyImage: "flag",
                emptyMessage: kind == .messages
                    ? "When somebody reports a private message, it shows up here."
                    : "When somebody reports a community, it shows up here.")
        }
        .listStyle(.plain)
        .navigationTitle("Reports for admins")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await reload() }
        .task(id: Filter(kind: kind, waitingOnly: waitingOnly)) { [kind, waitingOnly] in
            model.loader = { client, cursor in
                try await client.adminReports(about: kind, unresolvedOnly: waitingOnly, cursor: cursor)
            }
            await reload()
        }
        .sheet(item: $banning) { InstanceBanSheet(target: $0) { Task { await reload() } } }
        .sheet(item: $purging) { PurgeSheet(subject: $0) { Task { await reload() } } }
        .sheet(item: $removing) { target in
            RemoveCommunitySheet(target: target) { applyRemoval(target) }
        }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private func row(_ report: AdminReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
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
            subject(report)
            Text("Reported by \(report.reporter.fullName)")
                .font(.caption)
                .foregroundStyle(.secondary)
            if report.isResolved, let resolver = report.resolver {
                Text("Resolved by \(resolver.fullName)").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                if case let .community(community) = report.subject, community.isRemoved { flag("Removed", .red) }
                if report.isSenderBanned { flag("Banned", .red) }
                if report.isResolved { flag("Resolved", .green) }
                Spacer()
                if working.contains(report.id) {
                    ProgressView().controlSize(.small)
                } else {
                    Button(report.isResolved ? "Reopen" : "Resolve") { resolve(report) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                Menu { actions(report) } label: {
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

    @ViewBuilder private func subject(_ report: AdminReport) -> some View {
        switch report.subject {
        case let .message(message):
            Text(verbatim: "\(String(localized: "Message")) · u/\(message.creator.fullName)")
                .font(.caption).foregroundStyle(.secondary)
            // Admins judge what was sent, so the reported text comes first.
            Text(verbatim: report.originalText.isEmpty ? message.content : report.originalText)
                .font(.subheadline)
                .lineLimit(8)
                .textSelection(.enabled)
            if message.isDeleted {
                Text("Deleted by its sender").font(.caption).italic().foregroundStyle(.secondary)
            } else if !report.originalText.isEmpty, report.originalText != message.content {
                Text("Changed since the report.").font(.caption).foregroundStyle(.secondary)
            }
        case let .community(community):
            Button { openRoute(.community(community)) } label: {
                HStack(spacing: 10) {
                    AvatarView(url: community.iconURL, name: community.name, size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(community.title).font(.subheadline.weight(.medium))
                        Text(verbatim: "c/\(community.fullName)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let summary = community.summary, !summary.isEmpty {
                Text(summary.markdownPreview).font(.subheadline).lineLimit(4)
            }
        }
    }

    @ViewBuilder private func actions(_ report: AdminReport) -> some View {
        switch report.subject {
        case let .message(message):
            if !app.isMe(message.creator) {
                if report.isSenderBanned {
                    Button("Unban from instance…", systemImage: "person.fill.checkmark") {
                        banning = InstanceBanTarget(person: message.creator, bans: false)
                    }
                } else {
                    Button("Ban from instance…", systemImage: "person.fill.xmark", role: .destructive) {
                        banning = InstanceBanTarget(person: message.creator)
                    }
                }
                Button("Purge account…", systemImage: "trash.slash", role: .destructive) { purging = .person(message.creator) }
            }
            Divider()
            Button("Open u/\(message.creator.name)", systemImage: "person") { openRoute(.person(message.creator)) }
        case let .community(community):
            Button(community.isRemoved ? "Restore community…" : "Remove community…",
                   systemImage: community.isRemoved ? "arrow.uturn.backward" : "xmark.bin",
                   role: community.isRemoved ? nil : .destructive) {
                removing = CommunityRemovalTarget(community: community, removes: !community.isRemoved)
            }
            Button("Purge community…", systemImage: "trash.slash", role: .destructive) { purging = .community(community) }
            Divider()
            Button("Open c/\(community.name)", systemImage: "person.3") { openRoute(.community(community)) }
        }
        Button("Open reporter's profile", systemImage: "person.wave.2") { openRoute(.person(report.reporter)) }
    }

    private func flag(_ text: LocalizedStringKey, _ color: Color) -> some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(color)
            .background(color.opacity(0.15), in: Capsule())
    }

    private func reload() async {
        await model.reload(using: app.client)
        await app.refreshReportCount()
    }

    /// Lemmy settles the reports about a community when it is removed or restored.
    private func applyRemoval(_ target: CommunityRemovalTarget) {
        for var report in model.items {
            guard case var .community(community) = report.subject, community.id == target.community.id else { continue }
            community.isRemoved = target.removes
            report.subject = .community(community)
            model.replace(report)
        }
    }

    private func resolve(_ report: AdminReport) {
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
                self.error = error.shownMessage
            }
        }
    }
}
