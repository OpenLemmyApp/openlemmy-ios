import SwiftUI
import OpenLemmyKit

struct LoginView: View {
    let presetHost: String?
    var onFinish: (() -> Void)?

    @Environment(AppModel.self) private var model
    @State private var host = ""
    @State private var username = ""
    @State private var password = ""
    @State private var totp = ""
    @State private var needsTOTP = false
    @State private var working = false
    @State private var message: String?
    @State private var isError = false
    @State private var reset: ResetRequest?
    /// For the "Continue with …" buttons.
    @State private var signInInfo: InstanceInfo?
    @State private var oauthChoice: OAuthChoice?

    /// What was typed when "Forgot password?" was tapped. A plain flag would open the sheet
    /// with old values, because the body does not always read these fields.
    private struct ResetRequest: Identifiable {
        let id = UUID()
        let host: String
        let username: String
    }

    private enum Field { case host, username, password, totp }
    @FocusState private var focus: Field?

    private var canSubmit: Bool {
        !working && !username.isEmpty && !password.isEmpty
            && (presetHost != nil || (try? LemmyConnector.normalizeHost(host)) != nil)
            && (!needsTOTP || TwoFactorCode.digits(in: totp) != nil)
    }

    var body: some View {
        Form {
            if presetHost == nil {
                Section {
                    TextField("lemmy.world", text: $host)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .host)
                        .submitLabel(.next)
                        .onSubmit { focus = .username }
                } header: {
                    Text("Instance")
                } footer: {
                    Text("The server your account is on, the part after @ in your full username.")
                }
            }

            Section {
                TextField("Username or email", text: $username)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .username)
                    .submitLabel(.next)
                    .onSubmit { focus = .password }
                SecureField("Password", text: $password)
                    .textContentType(.password)
                    .focused($focus, equals: .password)
                    .submitLabel(.go)
                    .onSubmit { Task { await submit() } }
                if needsTOTP {
                    TextField("Two-factor code", text: $totp)
                        .textContentType(.oneTimeCode)
                        .keyboardType(.numberPad)
                        .focused($focus, equals: .totp)
                }
            }

            if let message {
                Section {
                    Label(message, systemImage: isError ? "exclamationmark.triangle" : "info.circle")
                        .foregroundStyle(isError ? .red : .secondary)
                }
            }

            Section {
                Button {
                    Task { await submit() }
                } label: {
                    HStack {
                        Spacer()
                        if working { ProgressView() } else { Text("Sign in").bold() }
                        Spacer()
                    }
                }
                .disabled(!canSubmit)
            }
            // Its own section: in one with the centred Sign in, the line between them
            // started under the centred text.
            Section {
                Button("Forgot password?") { reset = ResetRequest(host: host, username: username) }
                    .disabled(working)
            }

            OAuthProvidersSection(info: signInInfo, chosen: $oauthChoice)
        }
        .sheet(item: $oauthChoice) { choice in
            OAuthSignInView(firstAttempt: choice.attempt, info: choice.info, onFinish: onFinish)
        }
        .sheet(item: $reset) { request in
            ForgotPasswordView(presetHost: presetHost, host: request.host, username: request.username) { result in
                if presetHost == nil { host = result.host }
                if !result.email.isEmpty { username = result.email }
                password = result.password
                isError = false
                message = String(localized: "Your password was changed. Sign in with the new one.")
            }
        }
        .navigationTitle(presetHost.map { "Sign in to \($0)" } ?? String(localized: "Sign in"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { focus = presetHost == nil ? .host : .username }
        .task(id: try? LemmyConnector.normalizeHost(presetHost ?? host)) {
            signInInfo = nil
            guard let clean = try? LemmyConnector.normalizeHost(presetHost ?? host) else { return }
            if presetHost == nil { try? await Task.sleep(for: .milliseconds(600)) }
            guard !Task.isCancelled else { return }
            let found = try? await model.signInInfo(host: clean)
            guard !Task.isCancelled else { return }
            signInInfo = found
        }
    }

    private func submit() async {
        guard canSubmit else { return }
        working = true
        message = nil
        defer { working = false }
        do {
            let outcome = try await model.login(
                host: presetHost ?? host,
                username: username,
                password: password,
                totp: needsTOTP ? TwoFactorCode.digits(in: totp) : nil
            )
            switch outcome {
            case .signedIn:
                onFinish?()
            case let .pending(text):
                isError = false
                message = text
            }
        } catch let error as LemmyError where error.needsTOTP && !needsTOTP {
            needsTOTP = true
            isError = false
            message = error.localizedDescription
            focus = .totp
        } catch {
            isError = true
            message = error.localizedDescription
        }
    }
}
