import SwiftUI
import UniformTypeIdentifiers
import OpenLemmyKit

/// Sets a new password with the link the instance sends by email.
struct ForgotPasswordView: View {
    /// What the sign-in form can fill in afterwards.
    struct Result {
        let host: String
        let email: String
        let password: String
    }

    let presetHost: String?
    let onDone: (Result) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var host: String
    @State private var email: String
    @State private var hasLink = false
    /// The address the instance was asked to write to.
    @State private var sentTo: String?
    @State private var link = ""
    @State private var new = ""
    @State private var repeated = ""
    @State private var working = false
    @State private var error: String?
    @FocusState private var focus: Field?

    private enum Field { case host, email, link, new, repeated }

    init(presetHost: String?, host: String, username: String, onDone: @escaping (Result) -> Void) {
        self.presetHost = presetHost
        self.onDone = onDone
        _host = State(initialValue: presetHost ?? host)
        _email = State(initialValue: username.contains("@") ? username : "")
    }

    private var server: String? { try? LemmyConnector.normalizeHost(host) }
    private var address: String { email.trimmingCharacters(in: .whitespaces) }
    private var parsed: PasswordResetLink? { PasswordResetLink(link) }

    private var canAsk: Bool {
        !working && server != nil && address.wholeMatch(of: /[^\s@]+@[^\s@]+\.[^\s@]+/) != nil
    }

    private var linkHint: String? {
        guard !link.isEmpty else { return nil }
        guard let parsed else {
            return String(localized: "This is not a reset link. It looks like https://\(server ?? "example.org")/password_change/…")
        }
        if let other = parsed.host, let server, other != server {
            return String(localized: "This link is for \(other), not for \(server).")
        }
        return nil
    }

    private var passwordHint: String? {
        if !new.isEmpty, !PasswordRules.isValidLength(new) {
            return String(localized: "The new password must be \(PasswordRules.length.lowerBound) to \(PasswordRules.length.upperBound) characters.")
        }
        if !repeated.isEmpty, repeated != new {
            return String(localized: "The new passwords don't match.")
        }
        return nil
    }

    // The instance uses up the code even if it then refuses the password, so check everything here.
    private var canSave: Bool {
        !working && server != nil && parsed != nil && linkHint == nil
            && !new.isEmpty && new == repeated && passwordHint == nil
    }

    var body: some View {
        NavigationStack {
            Form {
                if hasLink { linkStep } else { emailStep }
            }
            .disabled(working)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(hasLink ? "New password" : "Forgot password")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(working || !new.isEmpty)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(working)
                }
            }
        }
    }

    // MARK: Steps

    @ViewBuilder private var hostSection: some View {
        if presetHost == nil {
            Section {
                TextField("lemmy.world", text: $host)
                    .textContentType(.URL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .host)
            } header: {
                Text("Instance")
            }
        }
    }

    @ViewBuilder private var emailStep: some View {
        hostSection
        Section {
            TextField("Email", text: $email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: .email)
                .submitLabel(.send)
                .onSubmit { ask() }
        } footer: {
            Text("The address your account was made with. \(server ?? String(localized: "The instance")) sends a link to it. An account without an email address can't be reset; only the instance's admins can help then.")
        }
        errorSection
        Section {
            submitButton("Send the link", enabled: canAsk, action: ask)
        }
        Section {
            Button("I already have a link") {
                error = nil
                hasLink = true
            }
        }
    }

    @ViewBuilder private var linkStep: some View {
        if let sentTo {
            Section {
                Label {
                    Text("If \(sentTo) belongs to an account on \(server ?? host), a link is on its way. Look in the spam folder too.")
                } icon: {
                    Image(systemName: "envelope")
                }
            }
        } else {
            hostSection
        }
        Section {
            HStack {
                TextField("Link from the email", text: $link)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .focused($focus, equals: .link)
                PasteButton(supportedContentTypes: [.url, .plainText], payloadAction: paste)
                .labelStyle(.iconOnly)
                .buttonBorderShape(.capsule)
            }
        } footer: {
            if let linkHint {
                Text(linkHint).foregroundStyle(.red)
            } else {
                Text("In your mail app, hold the link and copy it, then paste it here. It works once, and for one day.")
            }
        }
        Section {
            SecureField("New password", text: $new)
                .textContentType(.newPassword)
                .focused($focus, equals: .new)
                .submitLabel(.next)
                .onSubmit { focus = .repeated }
            SecureField("New password again", text: $repeated)
                .textContentType(.newPassword)
                .focused($focus, equals: .repeated)
                .submitLabel(.done)
        } footer: {
            if let passwordHint {
                Text(passwordHint).foregroundStyle(.red)
            } else {
                Text("\(PasswordRules.length.lowerBound) to \(PasswordRules.length.upperBound) characters. Every device and browser is signed out. Two-factor sign-in stays on if you use it.")
            }
        }
        errorSection
        Section {
            submitButton("Set new password", enabled: canSave, action: save)
        }
        Section {
            Button("Send a new link") {
                error = nil
                link = ""
                sentTo = nil
                hasLink = false
            }
        }
    }

    @ViewBuilder private var errorSection: some View {
        if let error {
            Section {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
        }
    }

    private func submitButton(_ title: LocalizedStringKey, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Spacer()
                if working { ProgressView() } else { Text(title).bold() }
                Spacer()
            }
        }
        .disabled(!enabled)
    }

    // MARK: Actions

    /// Mail apps copy a link as a URL, as text, or as both.
    private func paste(_ providers: [NSItemProvider]) {
        guard let provider = providers.first else { return }
        if provider.canLoadObject(ofClass: URL.self) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let text = url?.absoluteString else { return }
                Task { @MainActor in link = text }
            }
        } else {
            _ = provider.loadObject(ofClass: String.self) { text, _ in
                guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
                Task { @MainActor in link = text }
            }
        }
    }

    private func ask() {
        guard canAsk, let server else { return }
        let address = address
        run {
            let client = try await app.connector.connect(to: server).client
            do {
                try await client.requestPasswordReset(email: address)
            } catch LemmyError.server(code: "incorrect_login", _, _) {
                error = String(localized: "No account on \(server) uses this email address.")
                return
            }
            sentTo = address
            hasLink = true
        }
    }

    private func save() {
        guard canSave, let server, let code = parsed?.code else { return }
        let password = new
        run {
            let client = try await app.connector.connect(to: server).client
            do {
                try await client.resetPassword(code: code, to: password)
            } catch LemmyError.server(code: "token_not_found", _, _), LemmyError.server(code: "deleted", _, _) {
                error = String(localized: "This link no longer works. It may be used already or older than a day. Send a new one.")
                return
            } catch let failure as LemmyError {
                switch failure {
                case .transport, .decoding:
                    // The request may have arrived even though the answer did not.
                    error = String(localized: "\(failure.localizedDescription) The password may have changed anyway: try signing in with the new one first.")
                default:
                    error = String(localized: "\(failure.localizedDescription) If it fails again, send a new link: each one works only once.")
                }
                return
            }
            onDone(Result(host: server, email: address, password: password))
            dismiss()
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        working = true
        error = nil
        focus = nil
        Task {
            defer { working = false }
            do { try await action() } catch { self.error = error.localizedDescription }
        }
    }
}
