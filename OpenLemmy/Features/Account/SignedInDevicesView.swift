import SwiftUI
import OpenLemmyKit

/// The apps and browsers signed in to this account. Lemmy can't end a single login, so the
/// way out offered here is changing the password, which ends all of them but this one.
struct SignedInDevicesView: View {
    @Environment(AppModel.self) private var app
    @State private var logins: [LoginSession]?
    @State private var loadError: String?
    @State private var changingPassword = false

    var body: some View {
        List {
            if let logins {
                let current = logins.filter(\.isCurrent)
                let others = logins.filter { !$0.isCurrent }
                if !current.isEmpty {
                    Section("This device") {
                        ForEach(current) { LoginRow(login: $0) }
                    }
                }
                Section {
                    if others.isEmpty {
                        Text("No other devices").foregroundStyle(.secondary)
                    }
                    ForEach(others) { LoginRow(login: $0) }
                } header: {
                    // Without a match, this device is somewhere in the list too.
                    Text(current.isEmpty ? "Signed in" : "Other devices")
                } footer: {
                    Text("A login stays here until that app or browser signs out. The IP address is the one the instance saw when signing in; it can belong to a VPN or proxy.")
                }
                Section {
                    Button("Change password…") { changingPassword = true }
                } footer: {
                    Text("Lemmy can't sign out a single device. If you don't recognize one, change your password: that signs out every device except this one.")
                }
            } else if let loadError {
                ContentUnavailableView {
                    Label("Couldn't load the devices", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(loadError)
                } actions: {
                    Button("Try again") { Task { await load() } }
                }
            }
        }
        .overlay { if logins == nil && loadError == nil { ProgressView() } }
        .navigationTitle("Signed-in devices")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $changingPassword) {
            Task { await load() }
        } content: {
            ChangePasswordView()
        }
    }

    private func load() async {
        guard let client = app.client else { return }
        loadError = nil
        do {
            logins = try await client.logins()
        } catch {
            // An old list could hide a new login, so it doesn't stay up after a failure.
            guard !Task.isCancelled else { return }
            logins = nil
            loadError = error.localizedDescription
        }
    }
}

private struct LoginRow: View {
    let login: LoginSession

    private var summary: UserAgentSummary? { UserAgentSummary(login.userAgent) }

    private var title: String {
        guard let summary else { return String(localized: "Unknown app") }
        guard let system = summary.system else { return summary.name }
        return "\(summary.name) · \(system)"
    }

    private var icon: String {
        switch summary?.system {
        case "iPhone", "iOS", "Android": "iphone"
        case "iPad": "ipad"
        case "Windows", "Mac", "Linux", "ChromeOS": "laptopcomputer"
        default: "questionmark.app"
        }
    }

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                // Verbatim: the name comes from whatever signed in.
                Text(verbatim: title).lineLimit(2)
                Text(login.date, format: .dateTime.day().month().year().hour().minute())
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let ip = login.ip {
                    Text(verbatim: ip)
                        .font(.footnote.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        } icon: {
            Image(systemName: icon)
        }
        .accessibilityElement(children: .combine)
    }
}
