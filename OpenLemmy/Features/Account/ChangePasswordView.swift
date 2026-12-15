import SwiftUI
import OpenLemmyKit

/// Changes the account's password. Lemmy then ends every login, so the app takes the new
/// token it gets back and only other devices have to sign in again.
struct ChangePasswordView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var current = ""
    @State private var new = ""
    @State private var repeated = ""
    @State private var working = false
    @State private var error: String?
    @State private var outcome: AppModel.PasswordOutcome?
    @FocusState private var focus: Field?

    private enum Field { case current, new, repeated }

    /// What still has to be fixed, once there is something to say.
    private var hint: String? {
        if !new.isEmpty, !PasswordRules.isValidLength(new) {
            return String(localized: "The new password must be \(PasswordRules.length.lowerBound) to \(PasswordRules.length.upperBound) characters.")
        }
        if !new.isEmpty, new == current {
            return String(localized: "The new password is the same as the current one.")
        }
        if !repeated.isEmpty, repeated != new {
            return String(localized: "The new passwords don't match.")
        }
        return nil
    }

    private var canSave: Bool {
        !working && !current.isEmpty && !new.isEmpty && !repeated.isEmpty && hint == nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Current password", text: $current)
                        .textContentType(.password)
                        .focused($focus, equals: .current)
                        .submitLabel(.next)
                        .onSubmit { focus = .new }
                } footer: {
                    Text("For \(app.activeAccount?.title ?? "").")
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
                        .onSubmit { save() }
                } footer: {
                    if let hint {
                        Text(hint).foregroundStyle(.red)
                    } else {
                        Text("\(PasswordRules.length.lowerBound) to \(PasswordRules.length.upperBound) characters. You stay signed in here; every other device and browser is signed out.")
                    }
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .disabled(working)
            .navigationTitle("Change password")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(working)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if working {
                        ProgressView()
                    } else {
                        Button("Save") { save() }.disabled(!canSave)
                    }
                }
            }
            .alert(
                "Password changed",
                isPresented: Binding(get: { outcome != nil }, set: { if !$0 { outcome = nil } }),
                presenting: outcome
            ) { _ in
                Button("OK") { dismiss() }
            } message: { outcome in
                switch outcome {
                case .staysSignedIn:
                    Text("Other devices and browsers have to sign in again.")
                case .signInAgain:
                    Text("This device could not keep its login. Sign out and sign in again with the new password.")
                }
            }
        }
    }

    private func save() {
        guard canSave else { return }
        working = true
        error = nil
        // Not tied to the view: the new token has to be stored even if the sheet goes away.
        Task {
            defer { working = false }
            do {
                outcome = try await app.changePassword(from: current, to: new)
                current = ""
                new = ""
                repeated = ""
            } catch let failure as LemmyError {
                error = message(for: failure)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func message(for failure: LemmyError) -> String {
        switch failure {
        case .server(code: "incorrect_login", _, _):
            return String(localized: "The instance did not accept your current password.")
        case .transport, .decoding:
            // The request may have arrived even though the answer did not.
            return String(localized: "\(failure.localizedDescription) The password may have changed anyway. If the app says your session expired, sign in with the new one.")
        default:
            return failure.localizedDescription
        }
    }
}
