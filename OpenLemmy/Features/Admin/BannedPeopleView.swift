import SwiftUI
import OpenLemmyKit

/// People banned from the whole instance, to lift a ban early.
struct BannedPeopleView: View {
    @Environment(AppModel.self) private var app
    @State private var model = PagedListModel<BannedPerson> { _, _ in Page(items: [], nextCursor: nil) }
    @State private var unbanning: InstanceBanTarget?

    var body: some View {
        List {
            ForEach(model.items) { banned in
                row(banned)
                    .task { await model.loadMoreIfNeeded(current: banned, using: app.client) }
            }
            PagedListFooter(
                model: model, emptyTitle: "Nobody banned", emptyImage: "person.fill.checkmark",
                emptyMessage: app.client?.apiVersion == .v4
                    ? "People with an account here who are banned from the instance show up here."
                    : "People banned from the instance show up here.")
        }
        .listStyle(.plain)
        .navigationTitle("Banned people")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.reload(using: app.client) }
        .task {
            guard model.items.isEmpty else { return }
            model.loader = { client, cursor in try await client.bannedPeople(cursor: cursor) }
            await model.reload(using: app.client)
        }
        .sheet(item: $unbanning) { target in
            InstanceBanSheet(target: target) {
                Task { await model.reload(using: app.client) }
            }
        }
    }

    private func row(_ banned: BannedPerson) -> some View {
        HStack(spacing: 10) {
            NavigationLink(value: HomeRoute.person(banned.person)) {
                HStack(spacing: 10) {
                    PersonAvatarView(person: banned.person, size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(banned.person.shownName)
                        Text(verbatim: "u/\(banned.person.fullName)").font(.caption).foregroundStyle(.secondary)
                        if let expires = banned.expires {
                            Text("Until \(expires.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text("Without an end").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .swipeActions {
            Button("Unban", systemImage: "person.fill.checkmark") {
                unbanning = InstanceBanTarget(person: banned.person, bans: false)
            }
            .tint(.green)
        }
        .contextMenu {
            Button("Unban…", systemImage: "person.fill.checkmark") {
                unbanning = InstanceBanTarget(person: banned.person, bans: false)
            }
        }
    }
}
