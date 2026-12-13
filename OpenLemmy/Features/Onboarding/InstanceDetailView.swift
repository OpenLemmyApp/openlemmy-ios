import SwiftUI
import OpenLemmyKit

struct InstanceDetailView: View {
    let host: String
    var onFinish: (() -> Void)?

    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var info: InstanceInfo?
    @State private var error: String?
    @State private var joiningAsGuest = false

    var body: some View {
        List {
            if let info {
                Section {
                    HStack(spacing: 12) {
                        AvatarView(url: info.iconURL, name: info.name, size: 56)
                        VStack(alignment: .leading) {
                            Text(info.name).font(.title2.bold())
                            Text(info.host).foregroundStyle(.secondary)
                        }
                    }
                    if let summary = info.summary {
                        Text(summary.markdown)
                    }
                    LabeledContent("Sign-up") { RegistrationBadge(mode: info.registrationMode) }
                    if let active = info.activeUsersMonth {
                        LabeledContent("Active this month", value: active.compact)
                    }
                    LabeledContent("Lemmy version", value: info.version)
                }

                Section {
                    NavigationLink(value: OnboardingRoute.login(info.host)) {
                        Label("Sign in", systemImage: "person.crop.circle")
                    }
                    if info.registrationMode != .closed {
                        Button {
                            if let url = URL(string: "https://\(info.host)/signup") { openURL(url) }
                        } label: {
                            Label("Create an account", systemImage: "person.crop.circle.badge.plus")
                        }
                    }
                    Button {
                        Task { await browseAsGuest() }
                    } label: {
                        HStack {
                            Label("Look around first", systemImage: "eye")
                            if joiningAsGuest { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(joiningAsGuest)
                } footer: {
                    Text("You can read without an account. Sign in later to vote, comment and post.")
                }

                if let sidebar = info.sidebar {
                    Section("Rules and info") {
                        Text(sidebar.markdown)
                            .font(.callout)
                    }
                }
            } else if let error {
                ContentUnavailableView("Can't reach \(host)", systemImage: "wifi.exclamationmark", description: Text(error))
            } else {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
        .navigationTitle(host)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        do {
            info = try await model.connector.connect(to: host).info
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func browseAsGuest() async {
        joiningAsGuest = true
        defer { joiningAsGuest = false }
        do {
            try await model.addGuest(host: host)
            onFinish?()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
