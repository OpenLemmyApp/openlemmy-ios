import LocalAuthentication
import SwiftUI
import UIKit
import OpenLemmyKit

/// Privacy switches kept on this device for every account.
enum PrivacyPrefs {
    /// Face ID, Touch ID or the passcode when the app opens and when it comes back.
    static let appLockKey = "privacy.appLock"
    /// Covers the app in the app switcher and while it is in the background.
    static let coverKey = "privacy.hideInSwitcher"
    /// Strips utm_ and other tracking parameters from links you open or post. On by default.
    static let cleanLinksKey = "privacy.cleanLinks"
    /// Pictures from sites other than your instance load. On by default.
    static let externalImagesKey = "privacy.loadExternalImages"

    static var cleansLinks: Bool {
        UserDefaults.standard.object(forKey: cleanLinksKey) as? Bool ?? true
    }

    static func cleaned(_ url: URL) -> URL {
        cleansLinks ? TrackingParameters.removed(from: url) : url
    }
}

/// The lock and the app-switcher cover. They sit in a window of their own above everything,
/// sheets included.
@MainActor
@Observable
final class PrivacyShield {
    private(set) var isLocked: Bool
    private(set) var isAuthenticating = false
    private(set) var failure: String?
    private var window: UIWindow?
    /// Face ID is asked by itself once each time the app comes forward. After Cancel the
    /// Unlock button stays, instead of asking again and again.
    private var askedSinceForeground = false

    init() {
        isLocked = UserDefaults.standard.bool(forKey: PrivacyPrefs.appLockKey)
    }

    private var lockIsOn: Bool { UserDefaults.standard.bool(forKey: PrivacyPrefs.appLockKey) }
    private var coverIsOn: Bool { UserDefaults.standard.bool(forKey: PrivacyPrefs.coverKey) }

    /// What the phone offers: Face ID, Touch ID, Optic ID or only the passcode. Nil when
    /// the phone has no passcode, so nothing can lock the app.
    static var method: String? {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return nil }
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return String(localized: "Passcode")
        }
    }

    func phaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .background:
            askedSinceForeground = false
            if lockIsOn { isLocked = true }
            showWindow(if: lockIsOn || coverIsOn)
        case .inactive:
            // Face ID itself makes the app inactive for a moment.
            if !isAuthenticating { showWindow(if: isLocked || coverIsOn) }
        case .active:
            if isLocked && lockIsOn {
                showWindow(if: true)
                if !askedSinceForeground {
                    askedSinceForeground = true
                    Task { await unlock() }
                }
            } else {
                isLocked = false
                showWindow(if: false)
            }
        @unknown default:
            break
        }
    }

    func unlock() async {
        guard isLocked, !isAuthenticating else { return }
        isAuthenticating = true
        failure = nil
        defer { isAuthenticating = false }
        do {
            try await Self.authenticate(String(localized: "Unlock OpenLemmy"))
            isLocked = false
            showWindow(if: false)
        } catch {
            failure = Self.isCancel(error) ? nil : error.localizedDescription
        }
    }

    /// The person or the system closed the prompt: nothing to report.
    static func isCancel(_ error: any Error) -> Bool {
        guard let code = (error as? LAError)?.code else { return false }
        return [.userCancel, .systemCancel, .appCancel].contains(code)
    }

    /// Asks for Face ID or the passcode; used before turning the lock on, too.
    static func authenticate(_ reason: String) async throws {
        let context = LAContext()
        try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
    }

    private func showWindow(if shown: Bool) {
        if !shown {
            window?.isHidden = true
            window = nil
            return
        }
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState != .unattached }) else { return }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        let host = UIHostingController(rootView: ShieldView(shield: self))
        host.view.accessibilityViewIsModal = true
        window.rootViewController = host
        window.isHidden = false
        self.window = window
    }
}

/// What shows in the shield's window: a plain cover, with an unlock button when locked.
struct ShieldView: View {
    let shield: PrivacyShield

    var body: some View {
        ZStack {
            // Always dark: the lemmings are drawn light, as on their icons, and white
            // whiskers would vanish on white.
            Color.black.ignoresSafeArea()
            VStack(spacing: 16) {
                // The lemming of the icon the person picked, so the cover looks like their app.
                Image(AppIconChoice.current.coverMark)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 150, height: 150)
                    .accessibilityHidden(true)
                HStack(spacing: 8) {
                    if shield.isLocked {
                        Image(systemName: "lock.fill")
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Locked")
                    }
                    Text(verbatim: "OpenLemmy")
                }
                .font(.title2.bold())
                if shield.isLocked {
                    Button("Unlock") { Task { await shield.unlock() } }
                        .buttonStyle(.accentProminent)
                        .disabled(shield.isAuthenticating)
                    if let failure = shield.failure {
                        Text(failure).font(.footnote).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center).padding(.horizontal)
                    }
                }
            }
        }
        .environment(\.colorScheme, .dark)
    }
}
