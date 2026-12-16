import SwiftUI
import OpenLemmyKit

/// Account settings: which instance you're on, signing out and deleting the account.
/// Profile details live on the You tab; switching accounts is the button at its top left.
struct AccountSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var confirmingSignOut = false
    @State private var deletingAccount = false
    @State private var changingPassword = false

    var body: some View {
        List {
            if let account = app.activeAccount {
                Section("Signed in") {
                    LabeledContent("Account", value: account.title)
                    if let instance = app.instance {
                        LabeledContent("Instance", value: instance.host)
                        LabeledContent("Lemmy version", value: "\(instance.version) (API \(instance.apiVersion.rawValue))")
                    }
                }

                if !account.isGuest {
                    Section {
                        Button {
                            changingPassword = true
                        } label: {
                            Label("Change password", systemImage: "key")
                        }
                        .tint(.primary)
                        NavigationLink {
                            TwoFactorView()
                        } label: {
                            Label("Two-factor sign-in", systemImage: "lock.shield")
                        }
                        NavigationLink {
                            SignedInDevicesView()
                        } label: {
                            Label("Signed-in devices", systemImage: "laptopcomputer.and.iphone")
                        }
                        NavigationLink {
                            BlockedView()
                        } label: {
                            Label("Blocked", systemImage: "hand.raised")
                        }
                        if app.client?.hasInvites == true {
                            NavigationLink {
                                InvitesView()
                            } label: {
                                Label("Invites", systemImage: "person.badge.plus")
                            }
                        }
                        NavigationLink {
                            SettingsBackupView()
                        } label: {
                            Label("Back up and restore", systemImage: "externaldrive")
                        }
                    }
                }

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
        .navigationTitle("Account settings")
        .sheet(isPresented: $deletingAccount) {
            DeleteAccountView()
        }
        .sheet(isPresented: $changingPassword) {
            ChangePasswordView()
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
