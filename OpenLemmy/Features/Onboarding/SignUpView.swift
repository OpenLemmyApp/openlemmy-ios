import AVFoundation
import SwiftUI
import OpenLemmyKit

/// Makes an account on an instance. Asks only for what that instance needs.
struct SignUpView: View {
    let info: InstanceInfo
    var onFinish: (() -> Void)?

    @Environment(AppModel.self) private var app
    @State private var isPrivate = false
    @State private var showsNSFW = false
    @State private var username = ""
    /// The last name the app made up, to tell it from one the user typed.
    @State private var generated: String?
    @State private var email = ""
    @State private var password = ""
    @State private var repeated = ""
    @State private var answer = ""
    @State private var inviteCode = ""
    @State private var captcha = CaptchaModel()
    @State private var working = false
    @State private var error: String?
    @State private var outcome: AppModel.SignUpOutcome?
    @FocusState private var focus: Field?

    private enum Field { case username, email, password, repeated, answer, invite, captcha }

    private var name: String { username.trimmingCharacters(in: .whitespaces) }
    private var address: String { email.trimmingCharacters(in: .whitespaces) }
    private var needsAnswer: Bool { info.registrationMode == .requireApplication }
    private var needsInvite: Bool { info.registrationMode == .requireInvitation }

    private var nameHint: String? {
        guard !name.isEmpty, !UsernameRules.isValid(name, length: info.usernameLength) else { return nil }
        return String(localized: "\(info.usernameLength.lowerBound) to \(info.usernameLength.upperBound) letters, digits or _, without spaces.")
    }

    /// The same name in two places ties the accounts together.
    private var reusesName: Bool {
        isPrivate && app.accounts.accounts.contains {
            $0.host != info.host && $0.username?.lowercased() == name.lowercased()
        }
    }

    private var passwordHint: String? {
        if !password.isEmpty, !PasswordRules.isValidLength(password) {
            return String(localized: "The password must be \(PasswordRules.length.lowerBound) to \(PasswordRules.length.upperBound) characters.")
        }
        if !repeated.isEmpty, repeated != password {
            return String(localized: "The passwords don't match.")
        }
        return nil
    }

    private var isEmailFine: Bool {
        address.isEmpty ? !info.emailVerificationRequired : address.wholeMatch(of: /[^\s@]+@[^\s@]+\.[^\s@]+/) != nil
    }

    private var canSubmit: Bool {
        !working && !name.isEmpty && nameHint == nil && isEmailFine
            && !password.isEmpty && password == repeated && passwordHint == nil
            && (!needsAnswer || !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            && (!needsInvite || !inviteCode.trimmingCharacters(in: .whitespaces).isEmpty)
            && (!info.captchaEnabled || captcha.isAnswered)
    }

    var body: some View {
        if let outcome, outcome != .signedIn {
            SignUpDoneView(info: info, username: name, email: address, outcome: outcome, onFinish: onFinish)
        } else {
            form
        }
    }

    private var form: some View {
        Form {
            Section {
                Toggle("Private account", isOn: $isPrivate)
            } footer: {
                Text("For an account that doesn't lead back to you: the app makes up a random username. What you post on Lemmy can't be fully erased later, so decide this now.")
            }
            nameSection
            emailSection
            passwordSection
            if needsInvite { inviteSection }
            if needsAnswer { answerSection }
            if info.allowsNSFW {
                Section {
                    Toggle("Show NSFW content", isOn: $showsNSFW)
                } footer: {
                    Text("Off means \(info.host) sends no NSFW posts to this account at all. You can change it later in Settings → Content.")
                }
            }
            if info.captchaEnabled {
                CaptchaSection(model: captcha, onNew: { Task { await loadCaptcha() } })
                    .focused($focus, equals: .captcha)
            }
            if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }
            Section {
                Button {
                    submit()
                } label: {
                    HStack {
                        Spacer()
                        if working { ProgressView() } else { Text("Create account").bold() }
                        Spacer()
                    }
                }
                .disabled(!canSubmit)
            } footer: {
                Text("Your account will live on \(info.host), and its rules apply to you. You can read them on the previous screen.")
            }
        }
        .disabled(working)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Sign up on \(info.host)")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(working)
        .interactiveDismissDisabled(working || !name.isEmpty)
        .onChange(of: isPrivate) { _, isPrivate in
            if isPrivate, name.isEmpty || name == generated { suggest(UsernameGenerator.words) }
        }
        .task { if info.captchaEnabled { await loadCaptcha() } }
    }

    // MARK: Sections

    private var nameSection: some View {
        Section {
            HStack {
                TextField("Username", text: $username)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .username)
                    .submitLabel(.next)
                    .onSubmit { focus = .email }
                Menu {
                    Button("Two words", systemImage: "textformat") { suggest(UsernameGenerator.words) }
                    Button("Random letters", systemImage: "number") { suggest(UsernameGenerator.letters) }
                } label: {
                    Image(systemName: "dice").frame(width: 32, height: 32)
                } primaryAction: {
                    suggest(UsernameGenerator.words)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Make up a username")
            }
        } header: {
            Text("Username")
        } footer: {
            if let nameHint {
                Text(nameHint).foregroundStyle(.red)
            } else if reusesName {
                Text("You use this name on another instance. Anyone can connect the two accounts.").foregroundStyle(.orange)
            } else if !name.isEmpty {
                Text(verbatim: "u/\(name)@\(info.host)")
            } else {
                Text("It can't be changed later. The dice makes one up.")
            }
        }
    }

    private var emailSection: some View {
        Section {
            TextField(info.emailVerificationRequired ? "Email" : "Email (optional)", text: $email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: .email)
                .submitLabel(.next)
                .onSubmit { focus = .password }
        } footer: {
            switch (info.emailVerificationRequired, isPrivate) {
            case (true, true):
                Text("This instance needs one. Its admins can see it, so use an address that doesn't lead back to you, or pick an instance that asks for none.")
            case (true, false):
                Text("This instance needs one, and sends it a link to confirm. Other users don't see it.")
            case (false, true):
                Text("Best left empty: an email address is the usual link back to a person. Without one, a lost password can't be reset.")
            case (false, false):
                Text("Without one, a lost password can't be reset. Other users don't see it.")
            }
        }
    }

    private var passwordSection: some View {
        Section {
            SecureField("Password", text: $password)
                .textContentType(.newPassword)
                .focused($focus, equals: .password)
                .submitLabel(.next)
                .onSubmit { focus = .repeated }
            SecureField("Password again", text: $repeated)
                .textContentType(.newPassword)
                .focused($focus, equals: .repeated)
                .submitLabel(.done)
        } footer: {
            if let passwordHint {
                Text(passwordHint).foregroundStyle(.red)
            } else {
                Text("\(PasswordRules.length.lowerBound) to \(PasswordRules.length.upperBound) characters.")
            }
        }
    }

    private var inviteSection: some View {
        Section {
            TextField("Invite code", text: $inviteCode)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: .invite)
        } footer: {
            Text("This instance takes invited people only. The code is at the end of the invite link.")
        }
    }

    private var answerSection: some View {
        Section {
            if let question = info.applicationQuestion {
                MarkdownView(question, font: .subheadline)
            }
            TextField("Your answer", text: $answer, axis: .vertical)
                .lineLimit(3...10)
                .focused($focus, equals: .answer)
        } header: {
            Text("Application")
        } footer: {
            Text("The instance's admins read this and decide. It can take a few days.")
        }
    }

    // MARK: Actions

    private func suggest(_ make: (Int) -> String) {
        let name = make(info.usernameLength.upperBound)
        generated = name
        username = name
    }

    private func loadCaptcha() async {
        await captcha.load(using: app.connector.client(host: info.host, apiVersion: info.apiVersion, token: nil))
    }

    private func submit() {
        guard canSubmit else { return }
        working = true
        error = nil
        focus = nil
        // Not tied to the view: a new login has to be stored even if the screen goes away.
        Task {
            defer { working = false }
            let client = app.connector.client(host: info.host, apiVersion: info.apiVersion, token: nil)
            // Asked first, because a failed sign-up uses up the captcha.
            if await client.isUsernameTaken(name) {
                nameTaken()
                return
            }
            do {
                let outcome = try await app.signUp(on: info, SignUpForm(
                    username: name, password: password, email: address,
                    answer: needsAnswer ? answer : nil,
                    captchaID: captcha.item?.id, captchaAnswer: captcha.item == nil ? nil : captcha.answer.trimmingCharacters(in: .whitespaces),
                    inviteCode: needsInvite ? inviteCode.trimmingCharacters(in: .whitespaces) : nil,
                    showNSFW: info.allowsNSFW && showsNSFW))
                self.outcome = outcome
                if outcome == .signedIn { onFinish?() }
            } catch {
                if let failure = error as? LemmyError { show(failure) } else { self.error = error.localizedDescription }
                if info.captchaEnabled { await loadCaptcha() }
            }
        }
    }

    private func show(_ failure: LemmyError) {
        switch failure {
        case .server(code: "user_already_exists", _, _), .server(code: "username_already_taken", _, _):
            nameTaken()
        case .transport, .decoding:
            // The request may have arrived even though the answer did not.
            error = String(localized: "\(failure.localizedDescription) The account may have been made anyway: try signing in before you sign up again.")
        default:
            error = failure.localizedDescription
        }
    }

    private func nameTaken() {
        let old = name
        if old == generated {
            suggest(UsernameGenerator.words)
            error = String(localized: "\(old) is taken, so here is a new name. Check it and try again.")
        } else {
            error = String(localized: "Somebody already has the name \(old) here.")
            focus = .username
        }
    }
}

// MARK: - Captcha

@MainActor
@Observable
private final class CaptchaModel {
    private(set) var item: Captcha?
    private(set) var image: UIImage?
    private(set) var error: String?
    private(set) var isLoading = false
    /// The instance said it wants none after all.
    private(set) var isNotNeeded = false
    var answer = ""
    private var player: AVAudioPlayer?

    var isAnswered: Bool { isNotNeeded || (item != nil && !answer.trimmingCharacters(in: .whitespaces).isEmpty) }
    var hasSound: Bool { item?.wav.isEmpty == false }

    func load(using client: any LemmyClient) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        player?.stop()
        item = nil
        image = nil
        answer = ""
        error = nil
        do {
            let fresh = try await client.captcha()
            item = fresh
            image = fresh.flatMap { UIImage(data: $0.png) }
            isNotNeeded = fresh == nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    func play() {
        guard let item, hasSound else { return }
        // Asked for by hand, so it plays with the ringer off too.
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .duckOthers)
        player = try? AVAudioPlayer(data: item.wav)
        player?.play()
    }
}

private struct CaptchaSection: View {
    @Bindable var model: CaptchaModel
    let onNew: () -> Void

    var body: some View {
        if !model.isNotNeeded {
            Section {
                HStack(spacing: 12) {
                    Group {
                        if let image = model.image {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .accessibilityLabel(model.hasSound ? "Picture with characters. Use Play sound to hear them." : "Picture with characters. This instance has no recording of them.")
                        } else if let error = model.error {
                            Text(error).font(.footnote).foregroundStyle(.secondary)
                        } else {
                            ProgressView()
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 100)
                    VStack(spacing: 16) {
                        Button("New picture", systemImage: "arrow.clockwise", action: onNew)
                            .disabled(model.isLoading)
                        if model.hasSound {
                            Button("Play sound", systemImage: "speaker.wave.2") { model.play() }
                        }
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .font(.title3)
                }
                TextField("Characters in the picture", text: $model.answer)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
            } header: {
                Text("Are you human?")
            } footer: {
                Text("Capital or small letters don't matter.")
            }
        }
    }
}

// MARK: - Done

/// The account exists but can't be used yet: says what is left to do.
private struct SignUpDoneView: View {
    let info: InstanceInfo
    let username: String
    let email: String
    let outcome: AppModel.SignUpOutcome
    var onFinish: (() -> Void)?

    @Environment(AppModel.self) private var app
    @State private var working = false
    @State private var message: String?

    private var mustVerify: Bool { if case .waiting(verifyEmail: true, _) = outcome { true } else { false } }
    private var mustWait: Bool { if case .waiting(_, approval: true) = outcome { true } else { false } }

    var body: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 52)).foregroundStyle(.green)
                    Text("Your account was made").font(.title2.bold())
                    Text(verbatim: "u/\(username)@\(info.host)").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                if mustVerify {
                    Label("Open the email sent to \(email) and tap the link in it.", systemImage: "envelope")
                }
                if mustWait {
                    Label("Wait until an admin approves your application. This can take a few days.", systemImage: "hourglass")
                }
                Label("Then sign in with your username and password.", systemImage: "person.crop.circle")
            } header: {
                Text("What's left")
            } footer: {
                Text("Keep the password somewhere safe. The app has not stored it.")
            }
            Section {
                NavigationLink(value: OnboardingRoute.login(info.host)) { Text("Sign in") }
                if mustVerify, info.apiVersion == .v4 {
                    Button("Send the email again") {
                        run {
                            let client = app.connector.client(host: info.host, apiVersion: info.apiVersion, token: nil)
                            try await client.resendVerificationEmail(to: email)
                            message = String(localized: "Sent again. Look in the spam folder too.")
                        }
                    }
                }
                if app.accounts.accounts.isEmpty {
                    Button("Look around meanwhile") {
                        run {
                            try await app.addGuest(host: info.host)
                            onFinish?()
                        }
                    }
                }
            } footer: {
                if let message { Text(message) }
            }
            .disabled(working)
        }
        .navigationTitle("Almost done")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar {
            if let onFinish {
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: onFinish) }
            }
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        working = true
        message = nil
        Task {
            defer { working = false }
            do { try await action() } catch { message = error.localizedDescription }
        }
    }
}
