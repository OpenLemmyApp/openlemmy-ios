import CoreImage.CIFilterBuiltins
import SwiftUI
import UniformTypeIdentifiers
import OpenLemmyKit

/// Shows whether two-factor sign-in is on, and turns it on or off.
struct TwoFactorView: View {
    @Environment(AppModel.self) private var app
    @State private var isOn: Bool?
    @State private var loadError: String?
    @State private var sheet: Sheet?

    private enum Sheet: String, Identifiable {
        case setUp, turnOff
        var id: String { rawValue }
    }

    var body: some View {
        List {
            if let isOn {
                Section {
                    LabeledContent("Two-factor sign-in", value: isOn ? String(localized: "On") : String(localized: "Off"))
                } footer: {
                    Text("With this on, signing in needs a 6-digit code from an authenticator app as well as your password. Apple's Passwords app can make these codes.")
                }
                Section {
                    if isOn {
                        Button("Turn off…", role: .destructive) { sheet = .turnOff }
                    } else {
                        Button("Set up…") { sheet = .setUp }
                    }
                } footer: {
                    Text("Lemmy has no backup codes. If you lose the authenticator, only your instance's admins can help you get back in.")
                }
            } else if let loadError {
                ContentUnavailableView {
                    Label("Couldn't load your settings", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(loadError)
                } actions: {
                    Button("Try again") { Task { await load() } }
                }
            }
        }
        .overlay { if isOn == nil && loadError == nil { ProgressView() } }
        .navigationTitle("Two-factor sign-in")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .setUp: TwoFactorSetupView { isOn = true }
            case .turnOff: TwoFactorOffView { isOn = false }
            }
        }
    }

    private func load() async {
        guard let client = app.client else { return }
        loadError = nil
        do {
            isOn = try await client.accountSettings().settings.twoFactorEnabled
        } catch {
            if isOn == nil { loadError = error.localizedDescription }
        }
    }
}

extension LemmyClient {
    /// Turns two-factor on or off. If the answer is lost on the way, asks the instance what
    /// it has now, so the app never shows the wrong state for something this important.
    fileprivate func switchTwoFactor(_ enabled: Bool, code: String) async throws {
        do {
            guard try await setTwoFactor(enabled, code: code) == enabled else { throw LemmyError.unsupported }
        } catch let failure as LemmyError {
            switch failure {
            case .transport, .decoding:
                guard let now = try? await accountSettings().settings.twoFactorEnabled, now == enabled else { throw failure }
            default:
                throw failure
            }
        }
    }
}

/// The key as a QR code, a link and text, then a code to prove the authenticator works.
/// Two-factor stays off until the instance accepts that code.
private struct TwoFactorSetupView: View {
    let onDone: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var setup: TwoFactorSetup?
    @State private var qrCode: UIImage?
    @State private var loadError: String?
    @State private var code = ""
    @State private var working = false
    @State private var error: String?
    @State private var copied = false
    @State private var noAuthenticator = false

    var body: some View {
        NavigationStack {
            Form {
                if let setup {
                    keySection(setup)
                    TwoFactorCodeSection(
                        code: $code, error: error,
                        footer: "Enter the code the authenticator shows now. Two-factor turns on once it is accepted."
                    )
                } else if let loadError {
                    ContentUnavailableView {
                        Label("Couldn't start the setup", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(loadError)
                    } actions: {
                        Button("Try again") { Task { await start() } }
                    }
                }
            }
            .disabled(working)
            .overlay { if setup == nil && loadError == nil { ProgressView() } }
            .navigationTitle("Set up two-factor")
            .navigationBarTitleDisplayMode(.inline)
            // A swipe by mistake would throw away a key that may already be in the authenticator.
            .interactiveDismissDisabled()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if working {
                        ProgressView()
                    } else {
                        Button("Turn on") { turnOn() }
                            .disabled(setup == nil || TwoFactorCode.digits(in: code) == nil)
                    }
                }
            }
            .task { if setup == nil { await start() } }
            .alert("No authenticator app opened", isPresented: $noAuthenticator) {
                Button("OK") {}
            } message: {
                Text("Copy the key and add it in your authenticator app by hand.")
            }
        }
    }

    private func keySection(_ setup: TwoFactorSetup) -> some View {
        Section {
            Button {
                openURL(setup.url) { accepted in noAuthenticator = !accepted }
            } label: {
                Label("Add to an authenticator app", systemImage: "key.viewfinder")
            }
            if let qrCode {
                Image(uiImage: qrCode)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 180, height: 180)
                    .padding(12)
                    // Scanners need dark on light, in dark mode too.
                    .background(.white, in: .rect(cornerRadius: 12))
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("QR code with the key")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Key").font(.footnote).foregroundStyle(.secondary)
                Text(setup.groupedKey).font(.callout.monospaced())
            }
            Button {
                copy(setup.key)
            } label: {
                Label(copied ? "Copied" : "Copy key", systemImage: copied ? "checkmark" : "doc.on.doc")
            }
        } header: {
            Text("Add the key")
        } footer: {
            Text("On another device, scan the QR code. Keep the key somewhere safe too: Lemmy has no backup codes, and the key is not shown again. If you cancel and start over, the key changes; delete the old entry from the authenticator.")
        }
    }

    private func start() async {
        guard let client = app.client else { return }
        loadError = nil
        do {
            let setup = try await client.startTwoFactorSetup()
            qrCode = Self.qrCode(for: setup.url.absoluteString)
            self.setup = setup
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func turnOn() {
        guard let client = app.client, let digits = TwoFactorCode.digits(in: code), !working else { return }
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                try await client.switchTwoFactor(true, code: digits)
                onDone()
                dismiss()
            } catch {
                self.error = error.localizedDescription
                code = ""
            }
        }
    }

    /// Stays on this device and leaves the clipboard after two minutes.
    private func copy(_ key: String) {
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: key]],
            options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(120)]
        )
        copied = true
    }

    private static func qrCode(for text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage,
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}

private struct TwoFactorOffView: View {
    let onDone: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var working = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                TwoFactorCodeSection(
                    code: $code, error: error,
                    footer: "Enter a code from your authenticator app to turn two-factor off. After that your password alone is enough to sign in."
                )
            }
            .disabled(working)
            .navigationTitle("Turn off two-factor")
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
                        Button("Turn off", role: .destructive) { turnOff() }
                            .disabled(TwoFactorCode.digits(in: code) == nil)
                    }
                }
            }
        }
    }

    private func turnOff() {
        guard let client = app.client, let digits = TwoFactorCode.digits(in: code), !working else { return }
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                try await client.switchTwoFactor(false, code: digits)
                onDone()
                dismiss()
            } catch {
                self.error = error.localizedDescription
                code = ""
            }
        }
    }
}

private struct TwoFactorCodeSection: View {
    @Binding var code: String
    let error: String?
    let footer: LocalizedStringKey

    var body: some View {
        Section {
            // Above the field, where the keyboard can't cover it.
            if let error { Text(error).foregroundStyle(.red) }
            TextField("6-digit code", text: $code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .font(.title3.monospacedDigit())
        } header: {
            Text("Code")
        } footer: {
            Text(footer)
        }
    }
}
