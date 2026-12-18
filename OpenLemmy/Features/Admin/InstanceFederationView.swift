import SwiftUI
import OpenLemmyKit

/// The instances this one blocks, or the only ones it talks to.
struct InstanceFederationView: View {
    @Environment(AppModel.self) private var app
    @State private var kind: FederationKind = .blocked
    @State private var model = PagedListModel<KnownInstance> { _, _ in Page(items: [], nextCursor: nil) }
    @State private var editing: FederationChange?

    var body: some View {
        List {
            Picker("List", selection: $kind) {
                Text("Blocked").tag(FederationKind.blocked)
                Text("Allowed").tag(FederationKind.allowed)
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)

            ForEach(model.items) { instance in
                HStack(spacing: 12) {
                    AvatarView(url: instance.iconURL, name: instance.domain, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(instance.domain).font(.subheadline.weight(.medium))
                        if let software = instance.software {
                            Text(verbatim: [software, instance.version].compactMap { $0 }.joined(separator: " "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .swipeActions { removeButton(instance) }
                .contextMenu { removeButton(instance) }
                .task { await model.loadMoreIfNeeded(current: instance, using: app.client) }
            }

            PagedListFooter(
                model: model, emptyTitle: kind == .blocked ? "No blocked instances" : "No allow list",
                emptyImage: "server.rack",
                emptyMessage: kind == .blocked
                    ? "Blocked instances can't reach anyone here, and nothing from them shows up."
                    : "This instance talks to every instance it hasn't blocked. Adding one here changes that.")
        }
        .listStyle(.plain)
        .navigationTitle("Federation")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button(kind == .blocked ? "Block an instance" : "Allow an instance", systemImage: "plus") {
                editing = FederationChange(kind: kind, domain: "", adds: true, listIsEmpty: model.items.isEmpty)
            }
        }
        .refreshable { await model.reload(using: app.client) }
        .task(id: kind) { [kind] in
            model.loader = { client, cursor in try await client.knownInstances(kind, domain: nil, cursor: cursor) }
            await model.reload(using: app.client)
        }
        .sheet(item: $editing) { change in
            FederationSheet(change: change) { Task { await model.reload(using: app.client) } }
        }
    }

    private func removeButton(_ instance: KnownInstance) -> some View {
        Button(kind == .blocked ? "Unblock" : "Remove", systemImage: kind == .blocked ? "checkmark.circle" : "minus.circle") {
            editing = FederationChange(kind: kind, domain: instance.domain, adds: false, listIsEmpty: false)
        }
        .tint(kind == .blocked ? .green : .orange)
    }
}

/// Blocking or allowing an instance, or undoing that.
struct FederationChange: Identifiable, Hashable {
    let kind: FederationKind
    /// Empty when the admin types it in.
    let domain: String
    let adds: Bool
    /// Adding the first allowed instance turns the allow list on.
    let listIsEmpty: Bool

    var id: String { "\(kind)-\(domain)-\(adds)" }
}

struct FederationSheet: View {
    let change: FederationChange
    var onDone: () -> Void = {}

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var domain = ""
    @State private var reason = ""
    @State private var length: BanSheet.Length = .forever
    @State private var customEnd = Date.now.addingTimeInterval(14 * 86_400)
    @State private var isSending = false
    @State private var error: String?

    private var isBlock: Bool { change.kind == .blocked }
    private var cleanDomain: String? { InstanceDomain.clean(domain) }
    private var isOwnInstance: Bool { cleanDomain != nil && cleanDomain == app.activeAccount?.host.lowercased() }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if change.domain.isEmpty {
                        TextField("Address, like lemmy.example", text: $domain)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                    } else {
                        LabeledContent("Instance") { Text(verbatim: change.domain) }
                    }
                } footer: {
                    if isOwnInstance {
                        Text("This is your own instance.").foregroundStyle(.red)
                    } else {
                        Text(explanation)
                    }
                }
                if isBlock && change.adds && app.client?.apiVersion == .v4 {
                    Section {
                        Picker("How long", selection: $length) {
                            ForEach(BanSheet.Length.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        if length == .custom {
                            DatePicker("Ends", selection: $customEnd, in: Date.now.addingTimeInterval(3_600)...)
                        }
                    }
                }
                if app.client?.apiVersion == .v4 {
                    Section {
                        TextField("Reason (optional)", text: $reason, axis: .vertical).lineLimit(2...6)
                    } footer: {
                        Text("Everybody can read the reason in the moderation log.")
                    }
                }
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
                        Button(buttonTitle, role: isBlock && change.adds ? .destructive : nil) { send() }
                            .disabled(cleanDomain == nil || isOwnInstance)
                    }
                }
            }
            .interactiveDismissDisabled(isSending)
        }
        .onAppear { if domain.isEmpty { domain = change.domain } }
    }

    private var title: LocalizedStringKey {
        switch (isBlock, change.adds) {
        case (true, true): "Block instance"
        case (true, false): "Unblock instance"
        case (false, true): "Allow instance"
        case (false, false): "Remove from allow list"
        }
    }

    private var buttonTitle: LocalizedStringKey {
        switch (isBlock, change.adds) {
        case (true, true): "Block"
        case (true, false): "Unblock"
        case (false, true): "Allow"
        case (false, false): "Remove"
        }
    }

    private var explanation: LocalizedStringKey {
        switch (isBlock, change.adds) {
        case (true, true): "Nothing from it reaches this instance, and people here can't see or reach it. This is for everybody here, unlike a block in your own settings."
        case (true, false): "This instance talks to it again."
        case (false, true):
            change.listIsEmpty
                ? "Careful: once the allow list has an instance, this instance talks only to the instances on it."
                : "It is added to the instances this one talks to."
        case (false, false): "This instance stops talking to it. If the list becomes empty, it talks to every instance it hasn't blocked."
        }
    }

    private func send() {
        guard let client = app.client, let cleanDomain else { return }
        isSending = true
        error = nil
        let reason = String(reason.trimmingCharacters(in: .whitespacesAndNewlines).prefix(ModerationLimits.reason))
        let expires = isBlock && change.adds ? length.end(custom: customEnd) : nil
        Task {
            defer { isSending = false }
            do {
                if isBlock {
                    try await client.setInstanceBlocked(cleanDomain, change.adds, reason: reason, expires: expires)
                } else {
                    try await client.setInstanceAllowed(cleanDomain, change.adds, reason: reason)
                }
                onDone()
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
