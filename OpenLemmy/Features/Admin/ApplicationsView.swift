import SwiftUI
import OpenLemmyKit

/// Sign-up applications, for instances that ask new people a question before letting them in.
struct ApplicationsView: View {
    @Environment(AppModel.self) private var app
    @State private var waitingOnly = true
    @State private var model = PagedListModel<RegistrationApplication> { _, _ in Page(items: [], nextCursor: nil) }
    @State private var working: Set<Int> = []
    @State private var denying: RegistrationApplication?
    @State private var error: String?

    var body: some View {
        List {
            Picker("Show", selection: $waitingOnly) {
                Text("Waiting").tag(true)
                Text("All applications").tag(false)
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)

            ForEach(model.items) { application in
                row(application)
                    .task { await model.loadMoreIfNeeded(current: application, using: app.client) }
            }

            PagedListFooter(
                model: model, emptyTitle: waitingOnly ? "Nobody waiting" : "No applications",
                emptyImage: "person.crop.circle.badge.questionmark",
                emptyMessage: "When your instance asks new people to apply, their answers show up here.")
        }
        .listStyle(.plain)
        .navigationTitle("Applications")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await reload() }
        .task(id: waitingOnly) { [waitingOnly] in
            model.loader = { client, cursor in try await client.registrationApplications(waitingOnly: waitingOnly, cursor: cursor) }
            await reload()
        }
        .sheet(item: $denying) { application in
            DenyApplicationSheet(application: application) { decided in
                model.replace(decided)
                Task { await app.refreshReportCount() }
            }
        }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private func row(_ application: RegistrationApplication) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink(value: HomeRoute.person(application.person)) {
                HStack(spacing: 10) {
                    PersonAvatarView(person: application.person, size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: application.person.name).font(.headline)
                        if let email = application.email {
                            HStack(spacing: 4) {
                                Text(verbatim: email)
                                if application.isEmailVerified {
                                    Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                                        .accessibilityLabel("Verified")
                                }
                            }
                            .font(.caption).foregroundStyle(.secondary)
                        }
                        Text(application.published.shortAge).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if application.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("No answer").italic().foregroundStyle(.secondary)
            } else {
                MarkdownView(application.answer, font: .subheadline)
                    .padding(10)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
            }
            HStack {
                switch application.state {
                case .waiting:
                    if working.contains(application.id) {
                        ProgressView()
                    } else {
                        Button("Approve") { approve(application) }.buttonStyle(.borderedProminent)
                        Button("Deny…", role: .destructive) { denying = application }.buttonStyle(.bordered)
                    }
                case .approved:
                    StatusLabel(verbatim: approvedText(application), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case let .denied(reason):
                    VStack(alignment: .leading, spacing: 2) {
                        StatusLabel(verbatim: deniedText(application), systemImage: "xmark.circle.fill").foregroundStyle(.red)
                        if let reason { Text(reason).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
            .font(.subheadline)
        }
        .padding(.vertical, 6)
    }

    private func approvedText(_ application: RegistrationApplication) -> String {
        guard let admin = application.decidedBy else { return String(localized: "Approved") }
        return String(localized: "Approved by \(admin.name)")
    }

    private func deniedText(_ application: RegistrationApplication) -> String {
        guard let admin = application.decidedBy else { return String(localized: "Denied") }
        return String(localized: "Denied by \(admin.name)")
    }

    private func reload() async {
        await model.reload(using: app.client)
        await app.refreshReportCount()
    }

    private func approve(_ application: RegistrationApplication) {
        guard let client = app.client else { return }
        working.insert(application.id)
        Task {
            defer { working.remove(application.id) }
            do {
                model.replace(try await client.decide(applicationID: application.id, approve: true, denyReason: nil))
                await app.refreshReportCount()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

/// Turns an application down, with a reason that is emailed to them.
private struct DenyApplicationSheet: View {
    let application: RegistrationApplication
    let onDone: (RegistrationApplication) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""
    @State private var isSending = false
    @State private var error: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Reason (optional)", text: $reason, axis: .vertical)
                        .lineLimit(3...8)
                        .focused($isFocused)
                        .onAppear { isFocused = true }
                } footer: {
                    if application.email != nil {
                        Text("Lemmy emails them that they were turned down, with this reason.")
                    } else {
                        Text("They gave no email address, so they see the reason only when they try to sign in.")
                    }
                }
            }
            .navigationTitle("Deny \(application.person.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending {
                        ProgressView()
                    } else {
                        Button("Deny", role: .destructive) { deny() }
                    }
                }
            }
            .interactiveDismissDisabled(isSending)
            .alert("Couldn't deny", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: {
                Text(error ?? "")
            }
        }
    }

    private func deny() {
        guard let client = app.client else { return }
        isSending = true
        Task {
            defer { isSending = false }
            do {
                onDone(try await client.decide(applicationID: application.id, approve: false, denyReason: reason))
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
