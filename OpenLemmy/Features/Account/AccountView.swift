import SwiftUI
import OpenLemmyKit

struct AccountView: View {
    @Environment(AppModel.self) private var app
    @State private var addingAccount = false
    @State private var confirmingSignOut = false
    @State private var deletingAccount = false

    var body: some View {
        NavigationStack {
            List {
                if let account = app.activeAccount {
                    Section {
                        HStack(spacing: 14) {
                            AvatarView(url: account.avatarURL, name: account.username ?? account.host, size: 56)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(account.displayName ?? account.username ?? String(localized: "Guest"))
                                    .font(.title3.bold())
                                Text(account.title)
                                    .foregroundStyle(.secondary)
                                if let instance = app.instance {
                                    Text("Lemmy \(instance.version) · API \(instance.apiVersion.rawValue)")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("Accounts") {
                    ForEach(app.accounts.accounts) { account in
                        Button {
                            Task { await app.activate(account) }
                        } label: {
                            HStack {
                                AvatarView(url: account.avatarURL, name: account.username ?? account.host, size: 32)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(account.username ?? String(localized: "Guest"))
                                        .foregroundStyle(.primary)
                                    Text(account.host)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if account.id == app.activeAccount?.id {
                                    Image(systemName: "checkmark").foregroundStyle(.tint)
                                }
                            }
                        }
                        .tint(.primary)
                        .swipeActions {
                            Button("Remove", role: .destructive) {
                                Task { await app.signOut(account) }
                            }
                        }
                    }
                    Button {
                        addingAccount = true
                    } label: {
                        Label("Add account", systemImage: "plus")
                    }
                }

                Section {
                    NavigationLink {
                        AboutView()
                    } label: {
                        Label("About OpenLemmy", systemImage: "info.circle")
                    }
                }

                if let account = app.activeAccount {
                    Section {
                        Button(account.isGuest ? "Leave this instance" : "Sign out", role: .destructive) {
                            confirmingSignOut = true
                        }
                        if !account.isGuest {
                            Button("Delete account…", role: .destructive) {
                                deletingAccount = true
                            }
                        }
                    } footer: {
                        if !account.isGuest {
                            Text("Deleting removes your account from \(account.host) permanently. Signing out only removes it from this device.")
                        }
                    }
                    .confirmationDialog(
                        "Remove \(account.title) from this device?",
                        isPresented: $confirmingSignOut,
                        titleVisibility: .visible
                    ) {
                        Button(account.isGuest ? "Leave" : "Sign out", role: .destructive) {
                            Task { await app.signOut(account) }
                        }
                    }
                }
            }
            .navigationTitle("Account")
            .sheet(isPresented: $addingAccount) {
                OnboardingFlow(onFinish: { addingAccount = false })
            }
            .sheet(isPresented: $deletingAccount) {
                DeleteAccountView()
            }
        }
    }
}

/// Apple requires apps that let people sign in to also let them delete the account (5.1.1(v)).
struct DeleteAccountView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var deleteContent = false
    @State private var working = false
    @State private var error: String?
    @State private var confirming = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("This deletes **\(app.activeAccount?.title ?? "")** on its instance. It cannot be undone.")
                }
                Section {
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                    Toggle("Also delete my posts and comments", isOn: $deleteContent)
                } footer: {
                    Text("Copies already sent to other instances may stay there; that is up to those servers.")
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
                Section {
                    Button(role: .destructive) {
                        confirming = true
                    } label: {
                        HStack {
                            Spacer()
                            if working { ProgressView() } else { Text("Delete account").bold() }
                            Spacer()
                        }
                    }
                    .disabled(password.isEmpty || working)
                }
            }
            .navigationTitle("Delete account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .confirmationDialog("Delete this account permanently?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Delete permanently", role: .destructive) {
                    Task { await delete() }
                }
            }
        }
    }

    private func delete() async {
        working = true
        error = nil
        defer { working = false }
        do {
            try await app.deleteActiveAccount(password: password, deleteContent: deleteContent)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct AboutView: View {
    private let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"

    var body: some View {
        List {
            Section {
                LabeledContent("Version", value: version)
                LabeledContent("License", value: "GPL-3.0-or-later")
            }
            Section("Credits") {
                Text("OpenLemmy is an independent app and is not made by the Lemmy project.")
                Text("Lemmy logo by Andy Cuccaro, CC BY-SA 4.0.")
            }
            Section {
                Link(destination: URL(string: "https://join-lemmy.org")!) {
                    Label("About Lemmy", systemImage: "globe")
                }
            }
        }
        .navigationTitle("About")
    }
}
