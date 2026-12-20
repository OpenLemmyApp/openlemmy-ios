import SwiftUI
import OpenLemmyKit

/// Covers the app while Tor is switched on but not connected: nothing is sent until it is.
struct TorConnectingView: View {
    @Environment(AppModel.self) private var app
    @State private var confirmsTurningOff = false
    @State private var showsBridges = false

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image("TorOnion")
                .resizable()
                .scaledToFit()
                .frame(width: 64, height: 64)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("Connecting through Tor")
                .font(.title2.bold())
            switch app.tor.state {
            case let .connecting(progress, summary, warning):
                ProgressView(value: Double(progress), total: 100)
                    .frame(maxWidth: 260)
                    .accessibilityValue(Text("\(progress) percent"))
                Text(verbatim: "\(progress)% · \(summary)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if let warning {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                }
                Text("The first connection can take a little while. Nothing is sent until Tor is ready.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            case let .failed(message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
                Button("Try again") { app.tor.connect() }
                    .buttonStyle(.borderedProminent)
            case .off, .ready:
                ProgressView()
            }
            Spacer()
            // Where Tor itself is blocked, a bridge is the way in.
            Button("Bridges…") { showsBridges = true }
                .buttonStyle(.bordered)
            Button("Connect without Tor") { confirmsTurningOff = true }
                .buttonStyle(.bordered)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .sheet(isPresented: $showsBridges) {
            NavigationStack {
                List { TorBridgesSection() }
                    .navigationTitle("Bridges")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showsBridges = false }
                        }
                    }
            }
        }
        .confirmationDialog("Turn off Tor?", isPresented: $confirmsTurningOff, titleVisibility: .visible) {
            Button("Turn off Tor", role: .destructive) { app.tor.setEnabled(false) }
        } message: {
            Text("The app will connect directly. Instances and image hosts will see your IP address.")
        }
    }
}

/// Settings → Tor: the switch, what it does, and a way to check it.
struct TorSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var check: CheckState = .idle
    @State private var identityMessage: String?

    enum CheckState: Equatable {
        case idle, checking
        case done(LemmyConnector.TorCheck)
        case failed(String)
    }

    var body: some View {
        List {
            Section {
                Toggle("Connect over Tor", isOn: Binding(
                    get: { app.tor.isEnabled },
                    set: { app.tor.setEnabled($0); check = .idle }
                ))
                if app.tor.isEnabled {
                    LabeledContent("Status") { statusText }
                }
            } footer: {
                TorExplanation()
            }

            if app.tor.isReady {
                Section {
                    Button("Check connection") { runCheck() }
                        .disabled(check == .checking)
                    switch check {
                    case .idle: EmptyView()
                    case .checking: ProgressView()
                    case let .done(result):
                        Label(result.isTor ? "Requests arrive through Tor" : "Requests do NOT arrive through Tor",
                              systemImage: result.isTor ? "checkmark.shield" : "exclamationmark.triangle")
                            .foregroundStyle(result.isTor ? .green : .red)
                        LabeledContent("Seen from", value: result.ip)
                    case let .failed(message):
                        Text(message).foregroundStyle(.secondary)
                    }
                    Button("New identity") {
                        do {
                            try app.tor.newIdentity()
                            identityMessage = String(localized: "New requests use fresh circuits.")
                        } catch {
                            identityMessage = error.localizedDescription
                        }
                        check = .idle
                    }
                    if let identityMessage {
                        Text(identityMessage).font(.footnote).foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Check connection asks check.torproject.org where the app's requests come from.")
                }
            }

            TorBridgesSection()

            Section {
                LabeledContent("Tor version", value: app.tor.version)
                LabeledContent("Bridge transports", value: app.tor.transportsVersion)
            } footer: {
                Text("Tor and its bridge transports (obfs4 and Snowflake) are built into the app from the Tor Project's signed source code.")
            }
        }
        .navigationTitle("Tor")
        .navigationBarTitleDisplayMode(.inline)
        // A check result belongs to the connection it was made on.
        .onChange(of: app.tor.bridges) { check = .idle }
    }

    @ViewBuilder private var statusText: some View {
        switch app.tor.state {
        case .off: Text("Off")
        case let .connecting(progress, _, _): Text("Connecting… \(progress)%")
        case .ready: Text("Connected").foregroundStyle(.green)
        case .failed: Text("Not connected").foregroundStyle(.red)
        }
    }

    private func runCheck() {
        check = .checking
        Task {
            do {
                check = .done(try await app.connector.checkTor())
            } catch {
                check = .failed(error.localizedDescription)
            }
        }
    }
}

/// What the Tor switch does, in a few lines. Shown under the switch here and at sign up.
struct TorExplanation: View {
    var body: some View {
        Text("Everything the app loads goes through Tor, so instances and image hosts don't see your IP address. If Tor isn't connected, nothing is sent. Slower than a direct connection, and some instances block Tor. Signing in with another service and links you open in the browser don't use Tor.")
    }
}

/// Tor's mark in lists: an onion drawn for OpenLemmy, plain and faded rather than tinted.
struct TorOnionIcon: View {
    var body: some View {
        Image("TorOnion")
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }
}
