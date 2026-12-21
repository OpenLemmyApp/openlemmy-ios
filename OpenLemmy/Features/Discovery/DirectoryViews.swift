import SwiftUI
import OpenLemmyKit

// MARK: - People

/// Everyone the instance knows, Lemmy 1.0 and later.
struct PeopleView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openRoute) private var openRoute
    @State private var listing: ListingType = .local
    @State private var sort: PeopleSort = .postScore
    @State private var term = ""
    @State private var model = PagedListModel<PersonSummary> { _, _ in Page(items: [], nextCursor: nil) }

    private struct Filters: Hashable {
        let listing: ListingType
        let sort: PeopleSort
        let term: String
    }

    var body: some View {
        List {
            VStack(spacing: 8) {
                DirectorySearchField(prompt: "Find people by name", text: $term)
                HStack(spacing: 8) {
                    Menu {
                        Picker("People", selection: $listing) {
                            Label(app.activeAccount?.host ?? String(localized: "This instance"), systemImage: "house").tag(ListingType.local)
                            Label("All instances", systemImage: "globe").tag(ListingType.all)
                        }
                    } label: {
                        MenuChip(
                            title: listing == .local ? (app.activeAccount?.host ?? String(localized: "This instance")) : String(localized: "All instances"),
                            systemImage: listing == .local ? "house" : "globe"
                        )
                    }
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(PeopleSort.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                    } label: {
                        MenuChip(title: sort.title, systemImage: "arrow.up.arrow.down")
                    }
                    Spacer()
                }
            }
            .buttonStyle(.borderless)
            .tint(.primary)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)

            ForEach(model.items) { summary in
                Button { openRoute(.person(summary.person)) } label: { PersonSummaryRow(summary: summary) }
                    .buttonStyle(.plain)
                    .task { await model.loadMoreIfNeeded(current: summary, using: app.client) }
            }
            PagedListFooter(model: model, emptyTitle: "No people found", emptyImage: "person.2")
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("People")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.reload(using: app.client) }
        .task(id: Filters(listing: listing, sort: sort, term: term.trimmingCharacters(in: .whitespaces))) {
            if !term.isEmpty { try? await Task.sleep(for: .milliseconds(400)) }
            guard !Task.isCancelled else { return }
            let query = PeopleQuery(listing: listing, sort: sort, term: term.trimmingCharacters(in: .whitespaces))
            model.loader = { client, cursor in
                var page = query
                page.cursor = cursor
                return try await client.people(page)
            }
            await model.reload(using: app.client)
        }
    }
}

private struct PersonSummaryRow: View {
    let summary: PersonSummary

    var body: some View {
        HStack(spacing: 12) {
            SearchPersonRow(person: summary.person)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text(summary.postCount.compactLabel(one: "1 post") { "\($0) posts" })
                Text(summary.commentCount.compactLabel(one: "1 comment") { "\($0) comments" })
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }
}

extension PeopleSort {
    var title: String {
        switch self {
        case .postScore: String(localized: "Top posters")
        case .commentScore: String(localized: "Top commenters")
        case .new: String(localized: "Newest")
        case .old: String(localized: "Oldest")
        }
    }
}

// MARK: - Instances

/// The other instances this one talks to, allows or blocks.
struct KnownInstancesView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var kind: FederationKind = .linked
    @State private var term = ""
    @State private var blocking: BlockTarget?
    @State private var error: String?
    @State private var model = PagedListModel<KnownInstance> { _, _ in Page(items: [], nextCursor: nil) }

    private struct Filters: Hashable {
        let kind: FederationKind
        let term: String
    }

    var body: some View {
        List {
            VStack(spacing: 8) {
                Picker("Instances", selection: $kind) {
                    Text("Linked").tag(FederationKind.linked)
                    Text("Allowed").tag(FederationKind.allowed)
                    Text("Blocked").tag(FederationKind.blocked)
                }
                .pickerStyle(.segmented)
                DirectorySearchField(prompt: "Filter by address", text: $term)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)

            if kind == .blocked, let host = app.instance?.host {
                Text("\(host) has cut these instances off: their new posts and comments no longer reach it.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
            }

            ForEach(model.items) { instance in
                Button {
                    if let url = URL(string: "https://\(instance.domain)") { openURL(url) }
                } label: {
                    KnownInstanceRow(instance: instance, isBlocked: block(of: instance) != nil)
                }
                .buttonStyle(.plain)
                .swipeActions { blockButton(instance) }
                .contextMenu { blockButton(instance) }
                .task { await model.loadMoreIfNeeded(current: instance, using: app.client) }
            }
            PagedListFooter(
                model: model, emptyTitle: "No instances", emptyImage: "server.rack",
                emptyMessage: kind == .allowed
                    ? "This instance has no allow list: it talks to every instance it hasn't blocked."
                    : nil
            )
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Instances")
        .navigationBarTitleDisplayMode(.inline)
        .blockConfirmation($blocking, app: app) { error = $0 }
        .alert("Something went wrong", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
        .refreshable { await model.reload(using: app.client) }
        .task(id: Filters(kind: kind, term: term.trimmingCharacters(in: .whitespaces))) {
            if !term.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
            guard !Task.isCancelled else { return }
            let kind = kind
            let domain = term.trimmingCharacters(in: .whitespaces)
            model.loader = { client, cursor in try await client.knownInstances(kind, domain: domain, cursor: cursor) }
            await model.reload(using: app.client)
        }
    }

    private func block(of instance: KnownInstance) -> BlockedInstance? {
        app.me?.blockedInstances.first { $0.id == instance.id }
    }

    @ViewBuilder
    private func blockButton(_ instance: KnownInstance) -> some View {
        if let block = block(of: instance) {
            Button("Unblock", systemImage: "eye") {
                Task {
                    do { try await app.unblock(block) } catch { self.error = error.localizedDescription }
                }
            }
        } else if kind != .blocked, let target = app.blockableInstance(id: instance.id, host: instance.domain) {
            // On the Blocked list your instance has already cut them off: blocking again does nothing.
            // Red by tint: the destructive role would make the row slide away.
            Button("Block", systemImage: "nosign") {
                if app.requireSignIn() { blocking = .instance(target) }
            }
            .tint(.red)
        }
    }
}

private struct KnownInstanceRow: View {
    let instance: KnownInstance
    /// Blocked by you, not by the instance.
    let isBlocked: Bool

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(url: instance.iconURL, name: instance.domain, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(instance.domain).font(.subheadline.weight(.medium)).lineLimit(1)
                if let details {
                    Text(details).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if isBlocked {
                Text("Blocked by you").font(.caption).foregroundStyle(.red)
            }
            Image(systemName: "arrow.up.right.square").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    private var details: String? {
        let software = [instance.software, instance.version].compactMap { $0 }.joined(separator: " ")
        let parts = [instance.name, software.isEmpty ? nil : software].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

// MARK: - Multi-communities

/// Feeds made of several communities, Lemmy 1.0 and later.
struct MultiCommunitiesView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openRoute) private var openRoute
    @State private var listing: ListingType = .all
    @State private var sort: MultiCommunitySort = .subscribers
    @State private var term = ""
    @State private var model = PagedListModel<MultiCommunity> { _, _ in Page(items: [], nextCursor: nil) }

    private var isSignedIn: Bool { app.activeAccount?.isGuest == false }

    private struct Filters: Hashable {
        let listing: ListingType
        let sort: MultiCommunitySort
        let term: String
    }

    var body: some View {
        List {
            VStack(spacing: 8) {
                DirectorySearchField(prompt: "Find a multi-community", text: $term)
                HStack(spacing: 8) {
                    Menu {
                        Picker("Show", selection: $listing) {
                            ForEach(isSignedIn ? ListingType.allCases : [.all, .local], id: \.self) { listing in
                                Label(listing.title, systemImage: listing.systemImage).tag(listing)
                            }
                        }
                    } label: {
                        MenuChip(title: listing.title, systemImage: listing.systemImage)
                    }
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(MultiCommunitySort.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                    } label: {
                        MenuChip(title: sort.title, systemImage: "arrow.up.arrow.down")
                    }
                    Spacer()
                }
            }
            .buttonStyle(.borderless)
            .tint(.primary)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)

            ForEach(model.items) { multi in
                Button { openRoute(.multiCommunity(multi)) } label: { MultiCommunityRow(multi: multi) }
                    .buttonStyle(.plain)
                    .task { await model.loadMoreIfNeeded(current: multi, using: app.client) }
            }
            PagedListFooter(
                model: model, emptyTitle: "No multi-communities", emptyImage: "square.stack.3d.up",
                emptyMessage: "A multi-community puts several communities into one feed. People make them on the instance's website."
            )
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Multi-communities")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.reload(using: app.client) }
        .task(id: Filters(listing: listing, sort: sort, term: term.trimmingCharacters(in: .whitespaces))) {
            if !term.isEmpty { try? await Task.sleep(for: .milliseconds(400)) }
            guard !Task.isCancelled else { return }
            let query = MultiCommunityQuery(listing: listing, sort: sort, term: term.trimmingCharacters(in: .whitespaces))
            model.loader = { client, cursor in
                var page = query
                page.cursor = cursor
                return try await client.multiCommunities(page)
            }
            await model.reload(using: app.client)
        }
    }
}

struct MultiCommunityRow: View {
    let multi: MultiCommunity

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 40, height: 40)
                .background(Color(.secondarySystemBackground), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(multi.title).font(.body.weight(.semibold)).lineLimit(1)
                Text(verbatim: multi.fullName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Text("\(multi.communityCount) communities · \(multi.subscribers.compact) followers")
                    .font(.caption).foregroundStyle(.secondary)
                if let summary = multi.summary {
                    Text(summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if multi.subscription == .subscribed {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint).accessibilityLabel("Following")
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

extension MultiCommunitySort {
    var title: String {
        switch self {
        case .subscribers: String(localized: "Most followed")
        case .communities: String(localized: "Most communities")
        case .new: String(localized: "Newest")
        }
    }
}
