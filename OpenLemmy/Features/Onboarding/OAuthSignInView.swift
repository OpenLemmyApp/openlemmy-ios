import SwiftUI
import WebKit
import OpenLemmyKit

/// "Continue with …" buttons for the sign-in services the instance offers (Lemmy 1.0).
/// Empty until `info` is known; the screen loads it, since an empty section never runs tasks.
struct OAuthProvidersSection: View {
    let info: InstanceInfo?

    /// Shown by the screen, not by this section: a sheet on a section that SwiftUI
    /// rebuilds (the keyboard closing is enough) closes as soon as it opens.
    @Binding var chosen: OAuthChoice?

    @Environment(AppModel.self) private var app
    @State private var problem: String?

    var body: some View {
        if let info, !info.oauthProviders.isEmpty, app.tor.isEnabled {
            // The sign-in page is a web view, and WebKit has been shown to leak the real
            // address past an app's proxy. So with Tor on it isn't offered at all.
            Section {
                Label("Signing in with \(info.oauthProviders.map(\.name).formatted()) isn't available while Tor is on.",
                      image: "TorOnion")
                    .foregroundStyle(.secondary)
            } header: {
                Text("Or")
            } footer: {
                Text("Its sign-in page would load without Tor. Turn Tor off in Settings to use it.")
            }
        } else if let info, !info.oauthProviders.isEmpty {
                Section {
                    ForEach(info.oauthProviders) { provider in
                        Button {
                            do {
                                chosen = OAuthChoice(attempt: try app.startOAuth(with: provider, on: info), info: info)
                            } catch {
                                problem = error.shownMessage
                            }
                        } label: {
                            Label("Continue with \(provider.name)", systemImage: "person.badge.key")
                        }
                    }
                } header: {
                    Text("Or")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(info.oauthSignUpOpen
                             ? "If you have no account here yet, one is made for you."
                             : "Only for accounts this instance already knows from that service.")
                        Text("The service's own sign-in page opens inside the app, without keeping its cookies. Some services, Google among them, refuse to sign in inside apps.")
                        if let problem {
                            Text(problem).foregroundStyle(.red)
                        }
                    }
                }
        }
    }
}

/// The first trip is made when the button is tapped, once, so the sheet doesn't start
/// another when SwiftUI builds it again.
struct OAuthChoice: Identifiable {
    let attempt: OAuthAttempt
    let info: InstanceInfo
    var id: String { attempt.id }
}

/// One sign-in through a service: its page, then the details a new account needs.
struct OAuthSignInView: View {
    let info: InstanceInfo
    var onFinish: (() -> Void)?
    private let provider: OAuthProvider

    init(firstAttempt: OAuthAttempt, info: InstanceInfo, onFinish: (() -> Void)? = nil) {
        self.info = info
        self.onFinish = onFinish
        provider = firstAttempt.provider
        _step = State(initialValue: .browsing(firstAttempt))
    }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    private enum Step {
        case browsing(OAuthAttempt)
        case sending
        /// Something to fill in or a failure to retry after.
        case details
        case finished(String)
    }

    @State private var step: Step
    /// One private cookie jar for the whole sheet: a second trip, after Lemmy asked for a
    /// username, then doesn't ask for the password again. Gone when the sheet closes.
    @State private var store = WKWebsiteDataStore.nonPersistent()
    @State private var pageHost: String?
    @State private var problem: String?
    @State private var needsUsername = false
    @State private var needsAnswer = false
    @State private var needsTOTP = false
    @State private var username = ""
    @State private var answer = ""
    @State private var totp = ""

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(provider.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
        }
        .interactiveDismissDisabled(isSending)
    }

    private var isSending: Bool {
        if case .sending = step { true } else { false }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .browsing where app.tor.isEnabled:
            // Tor was switched on while this was open; the web view would not use it.
            ContentUnavailableView("Not available while Tor is on", image: "TorOnion",
                                   description: Text("This sign-in page would load without Tor."))
        case let .browsing(attempt):
            OAuthWebView(attempt: attempt, store: store, pageHost: $pageHost) { answer in
                received(answer, for: attempt)
            }
            .ignoresSafeArea(edges: .bottom)
            .safeAreaInset(edge: .top, spacing: 0) {
                // Who gets the password: the page's own address, not its looks.
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill").font(.caption)
                    Text(verbatim: pageHost ?? provider.authorizationEndpoint.host() ?? "")
                        .font(.footnote.weight(.medium))
                        .lineLimit(1)
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(.bar)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text("Page address \(pageHost ?? "")"))
            }
        case .sending:
            ProgressView("Signing in…")
        case .details:
            detailsForm
        case let .finished(message):
            ContentUnavailableView {
                Label("Almost there", systemImage: "envelope.badge")
            } description: {
                Text(message)
            } actions: {
                Button("Done") { dismiss() }.buttonStyle(.accentProminent)
            }
        }
    }

    private var detailsForm: some View {
        Form {
            if let problem {
                Section {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }
            if needsUsername {
                Section {
                    HStack {
                        TextField("Username", text: $username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Generate") {
                            username = UsernameGenerator.words(maxLength: info.usernameLength.upperBound)
                        }
                        .buttonStyle(.borderless)
                    }
                } header: {
                    Text("Your new account")
                } footer: {
                    Text("There is no account here for you yet. Pick a name for it: letters, digits and _. It can't be changed later, and everyone can see it.")
                }
            }
            if needsAnswer {
                Section {
                    TextField("Your answer", text: $answer, axis: .vertical).lineLimit(3...8)
                } header: {
                    Text("The instance asks")
                } footer: {
                    if let question = info.applicationQuestion {
                        Text(question)
                    }
                }
            }
            if needsTOTP {
                Section {
                    TextField("Two-factor code", text: $totp)
                        .textContentType(.oneTimeCode)
                        .keyboardType(.numberPad)
                } footer: {
                    Text("This account has two-factor sign-in on.")
                }
            }
            Section {
                Button {
                    begin()
                } label: {
                    Text(needsUsername || needsAnswer || needsTOTP ? "Continue" : "Try again")
                        .bold()
                        .frame(maxWidth: .infinity)
                }
                .disabled(!canContinue)
            } footer: {
                if needsUsername || needsAnswer || needsTOTP {
                    Text("\(provider.name) opens once more to confirm it's you.")
                }
            }
        }
    }

    private var canContinue: Bool {
        (!needsUsername || UsernameRules.isValid(username, length: info.usernameLength))
            && (!needsAnswer || !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            && (!needsTOTP || TwoFactorCode.digits(in: totp) != nil)
    }

    /// Every trip is new: the service accepts a code once.
    private func begin() {
        pageHost = nil
        do {
            step = .browsing(try app.startOAuth(with: provider, on: info))
        } catch {
            problem = error.shownMessage
            step = .details
        }
    }

    /// There's no account here for this person yet: ask for a name, and the answer when the
    /// instance wants one.
    private func askForNewAccount() {
        needsUsername = true
        if username.isEmpty { username = UsernameGenerator.words(maxLength: info.usernameLength.upperBound) }
        needsAnswer = needsAnswer || info.registrationMode == .requireApplication
    }

    private func received(_ answer: OAuthAttempt.Answer, for attempt: OAuthAttempt) {
        switch answer {
        case .notRedirect:
            return
        case let .failed(message):
            problem = message.map { String(localized: "\(provider.name) said: \($0)") }
                ?? String(localized: "The sign-in didn't finish. Try again.")
            step = .details
        case let .code(code):
            send(attempt, code: code)
        }
    }

    private func send(_ attempt: OAuthAttempt, code: String) {
        step = .sending
        let request = OAuthSignIn(
            attempt: attempt, code: code,
            username: needsUsername ? username : nil,
            answer: needsAnswer ? answer.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
            totp: needsTOTP ? TwoFactorCode.digits(in: totp) : nil)
        Task {
            do {
                switch try await app.signIn(with: request, on: info) {
                case .signedIn:
                    dismiss()
                    onFinish?()
                case let .pending(message):
                    step = .finished(message)
                }
            } catch let error as LemmyError {
                problem = nil
                switch error.code {
                case "registration_username_required":
                    askForNewAccount()
                case "registration_application_answer_required":
                    // Lemmy checks the answer first and only for a new account, which always
                    // needs a name too: ask for both now, so the service's page opens once more,
                    // not twice.
                    askForNewAccount()
                    needsAnswer = true
                case "missing_totp_token":
                    needsTOTP = true
                default:
                    problem = error.shownMessage
                }
                step = .details
            } catch {
                problem = error.shownMessage
                step = .details
            }
        }
    }
}

/// The service's sign-in page. It never loads the way back to the instance: the code in
/// that address is taken out here and the page stops.
private struct OAuthWebView: UIViewRepresentable {
    let attempt: OAuthAttempt
    let store: WKWebsiteDataStore
    @Binding var pageHost: String?
    let onAnswer: (OAuthAttempt.Answer) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = store
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        context.coordinator.load(attempt, in: view)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.loadedState != attempt.state {
            context.coordinator.load(attempt, in: view)
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: OAuthWebView
        var loadedState: String?
        private var answered = false

        init(_ parent: OAuthWebView) { self.parent = parent }

        func load(_ attempt: OAuthAttempt, in view: WKWebView) {
            loadedState = attempt.state
            answered = false
            view.load(URLRequest(url: attempt.authorizationURL))
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = navigationAction.request.url else { return .cancel }
            let answer = parent.attempt.answer(for: url)
            guard answer == .notRedirect else {
                if !answered {
                    answered = true
                    parent.onAnswer(answer)
                }
                return .cancel
            }
            // Web pages only: no app links, phone numbers or plain http.
            guard url.scheme?.lowercased() == "https" || url.absoluteString == "about:blank" else { return .cancel }
            if navigationAction.targetFrame?.isMainFrame ?? true, let host = url.host() {
                parent.pageHost = host
            }
            return .allow
        }
    }
}
