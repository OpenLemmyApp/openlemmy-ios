import SwiftUI
import OpenLemmyKit

/// First run, and "Add account" later: pick an instance, then sign in or browse as a guest.
struct OnboardingFlow: View {
    /// Set when shown as a sheet, so the flow can close itself.
    var onFinish: (() -> Void)?
    /// Skips the welcome and starts at choosing an instance, for when the person already
    /// said they want to make an account. Cancel there closes the flow.
    var startsAtInstancePicker = false

    init(startsAtInstancePicker: Bool = false, onFinish: (() -> Void)? = nil) {
        self.startsAtInstancePicker = startsAtInstancePicker
        self.onFinish = onFinish
    }

    var body: some View {
        NavigationStack {
            root
                .navigationDestination(for: OnboardingRoute.self) { route in
                    switch route {
                    case .pickInstance:
                        InstancePickerView(onFinish: onFinish)
                    case let .instance(host):
                        InstanceDetailView(host: host, onFinish: onFinish)
                    case let .login(host):
                        LoginView(presetHost: host, onFinish: onFinish)
                    case let .signUp(info):
                        SignUpView(info: info, onFinish: onFinish)
                    }
                }
        }
        // Here, not at each place that opens it: one of them forgot, and the switches went
        // white on white.
        .appAccent()
    }
}

extension OnboardingFlow {
    @ViewBuilder
    fileprivate var root: some View {
        if startsAtInstancePicker {
            InstancePickerView(onFinish: onFinish)
                .toolbar {
                    if let onFinish {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel", action: onFinish)
                        }
                    }
                }
        } else {
            WelcomeView(onFinish: onFinish)
        }
    }
}

enum OnboardingRoute: Hashable {
    case pickInstance
    case instance(String)
    case login(String?)
    case signUp(InstanceInfo)
}

struct WelcomeView: View {
    var onFinish: (() -> Void)?
    @Environment(AppModel.self) private var app
    @State private var showsTorInfo = false
    @State private var joiningAsGuest = false
    @State private var guestError: String?
    @State private var document: ProjectDocuments.Document?

    /// Where "Look around" reads from: the largest instance, so All has the most in it.
    static let guestHost = "lemmy.world"

    var body: some View {
        // Scrolls only where it doesn't fit: small phones and large text.
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .sheet(item: $document) { document in
            NavigationStack {
                ProjectDocumentView(document: document)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { self.document = nil }
                        }
                    }
            }
            .appAccent()
        }
        .alert("Can't reach \(Self.guestHost)", isPresented: Binding(
            get: { guestError != nil }, set: { if !$0 { guestError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(guestError ?? "")
        }
        .alert("Connect over Tor", isPresented: $showsTorInfo) {
            Button("OK", role: .cancel) {}
        } message: {
            TorExplanation()
        }
        .toolbar {
            if let onFinish {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onFinish)
                }
            }
        }
    }

    private var content: some View {
        VStack(spacing: 24) {
            Spacer()
            Image("LemmingMark")
                .resizable()
                .scaledToFit()
                .frame(width: 190)
                .accessibilityHidden(true)
            VStack(spacing: 8) {
                Text("OpenLemmy")
                    .font(.largeTitle.bold())
                Text("Communities you know, on a network nobody owns.")
                    .font(.title3)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
            Text("Lemmy is made of many independent servers called instances. Your account lives on one, and you can read and join communities on all of them.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal)
            Spacer()
            VStack(spacing: 12) {
                NavigationLink(value: OnboardingRoute.pickInstance) {
                    Text("Create an account")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.accentProminent)
                .controlSize(.large)

                NavigationLink(value: OnboardingRoute.login(nil)) {
                    Text("I already have an account")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button {
                    Task { await lookAround() }
                } label: {
                    HStack(spacing: 8) {
                        Text("Look around without an account")
                        if joiningAsGuest { ProgressView() }
                    }
                }
                .disabled(joiningAsGuest)
                .padding(.top, 4)

                // Before any instance is contacted: the instance list is a request too.
                HStack {
                    Toggle(isOn: Binding(get: { app.tor.isEnabled }, set: { app.tor.setEnabled($0) })) {
                        Label { Text("Connect over Tor") } icon: { TorOnionIcon() }
                    }
                    Button {
                        showsTorInfo = true
                    } label: {
                        Image(systemName: "info.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("About Tor")
                }
                .padding(.top, 8)

                // The links are caught below and never leave the app.
                Text("By continuing you agree to the [terms of use](openlemmy-document:terms) and the [privacy policy](openlemmy-document:privacy).")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                    .environment(\.openURL, OpenURLAction { url in
                        document = url.absoluteString.hasSuffix("terms") ? .terms : .privacy
                        return .handled
                    })
            }
        }
        .padding(24)
    }

    /// Reads All on a large instance as a guest. Guests never see NSFW posts.
    private func lookAround() async {
        joiningAsGuest = true
        defer { joiningAsGuest = false }
        do {
            try await app.addGuest(host: Self.guestHost)
            onFinish?()
        } catch {
            guestError = error.shownMessage
        }
    }
}
