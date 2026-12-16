import SwiftUI
import OpenLemmyKit

/// First run, and "Add account" later: pick an instance, then sign in or browse as a guest.
struct OnboardingFlow: View {
    /// Set when shown as a sheet, so the flow can close itself.
    var onFinish: (() -> Void)?

    var body: some View {
        NavigationStack {
            WelcomeView(onFinish: onFinish)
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

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "bubble.left.and.text.bubble.right.fill")
                .font(.system(size: 72))
                .foregroundStyle(.tint)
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
                    Text("Choose an instance")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                NavigationLink(value: OnboardingRoute.login(nil)) {
                    Text("I already have an account")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
        .padding(24)
        .toolbar {
            if let onFinish {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onFinish)
                }
            }
        }
    }
}
