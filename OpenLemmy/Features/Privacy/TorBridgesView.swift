import SwiftUI
import OpenLemmyTor

/// Settings → Tor → Bridges, also offered while Tor is connecting.
struct TorBridgesSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Section {
            Picker("Bridges", selection: Binding(
                get: { app.tor.bridges.mode },
                set: { mode in
                    var settings = app.tor.bridges
                    settings.mode = mode
                    app.tor.setBridges(settings)
                }
            )) {
                Text("None").tag(BridgeSettings.Mode.none)
                Text(verbatim: "Snowflake").tag(BridgeSettings.Mode.snowflake)
                Text("obfs4, built in").tag(BridgeSettings.Mode.obfs4)
                if !app.tor.bridges.customLines.isEmpty {
                    Text("My own bridges (\(app.tor.bridges.customLines.count))").tag(BridgeSettings.Mode.custom)
                }
            }
            NavigationLink("Use my own bridges…") { CustomBridgesView() }
        } header: {
            Text("Bridges")
        } footer: {
            BridgeExplanation(mode: app.tor.bridges.mode)
        }
    }
}

struct BridgeExplanation: View {
    let mode: BridgeSettings.Mode

    var body: some View {
        switch mode {
        case .none:
            Text("Tor connects to the Tor network directly. If Tor is blocked where you are, pick a bridge.")
        case .snowflake:
            Text("Through short-lived proxies run by volunteers, which look like a video call. Nothing to set up, but slower. The volunteer's proxy sees your IP address, and to find one the app first asks Snowflake's broker through a content delivery network.")
        case .obfs4:
            Text("The public obfs4 bridges Tor Browser has built in. Fast, but their addresses are public, so some countries block them. The bridge sees your IP address.")
        case .custom:
            Text("Bridges you added. Private bridges from bridges.torproject.org are blocked less often. The bridge sees your IP address.")
        }
    }
}

/// Paste bridge lines from bridges.torproject.org (obfs4 or Snowflake).
struct CustomBridgesView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var text = ""
    @State private var rejected: [String] = []

    private var parsed: TorBridges.Parsed { TorBridges.parse(text) }

    var body: some View {
        Form {
            Section {
                TextEditor(text: $text)
                    .font(.footnote.monospaced())
                    .frame(minHeight: 160)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityLabel("Bridge lines")
            } header: {
                Text("Bridge lines")
            } footer: {
                Text("One per line, as bridges.torproject.org gives them, for example “obfs4 1.2.3.4:443 … cert=… iat-mode=0”. obfs4 and Snowflake bridges work in this app.")
            }
            if !rejected.isEmpty {
                Section("Not used") {
                    ForEach(rejected, id: \.self) { line in
                        Text(line).font(.footnote.monospaced()).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
            Section {
                Button("Use these bridges (\(parsed.lines.count))") { save() }
                    .disabled(parsed.lines.isEmpty)
                Button("Get bridges from the Tor Project") {
                    openURL(URL(string: "https://bridges.torproject.org/options")!)
                }
            } footer: {
                Text("The website asks you to solve a picture test. Bridges are also sent by email (bridges@torproject.org, from Gmail or Riseup) and by Telegram (@GetBridgesBot).")
            }
        }
        .navigationTitle("My own bridges")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if text.isEmpty { text = app.tor.bridges.customLines.joined(separator: "\n") }
        }
    }

    private func save() {
        let result = parsed
        rejected = result.rejected
        guard !result.lines.isEmpty else { return }
        app.tor.setBridges(BridgeSettings(mode: .custom, customLines: result.lines))
        if result.rejected.isEmpty { dismiss() }
    }
}
