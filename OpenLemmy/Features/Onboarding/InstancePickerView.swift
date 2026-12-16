import SwiftUI
import OpenLemmyKit

/// Loads live details for the suggested instances.
@MainActor
@Observable
final class InstancePreviews {
    private(set) var infos: [String: InstanceInfo] = [:]
    private(set) var failed: Set<String> = []
    private var loaded = false

    func load(using connector: LemmyConnector) async {
        guard !loaded else { return }
        loaded = true
        await withTaskGroup(of: (String, InstanceInfo?).self) { group in
            for suggestion in InstanceDirectory.suggestions {
                group.addTask {
                    let info = try? await connector.connect(to: suggestion.host).info
                    return (suggestion.host, info)
                }
            }
            for await (host, info) in group {
                if let info { infos[host] = info } else { failed.insert(host) }
            }
        }
    }
}

struct InstancePickerView: View {
    var onFinish: (() -> Void)?

    @Environment(AppModel.self) private var model
    @State private var previews = InstancePreviews()
    @State private var customHost = ""

    private var grouped: [(SuggestedInstance.Category, [SuggestedInstance])] {
        SuggestedInstance.Category.allCases.compactMap { category in
            let items = InstanceDirectory.suggestions
                .filter { $0.category == category && !previews.failed.contains($0.host) }
            return items.isEmpty ? nil : (category, items)
        }
    }

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("example.org", text: $customHost)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .submitLabel(.go)
                    if let host = try? LemmyConnector.normalizeHost(customHost) {
                        NavigationLink(value: OnboardingRoute.instance(host)) { EmptyView() }
                            .frame(width: 24)
                    }
                }
            } header: {
                Text("Know where you want to go?")
            }

            ForEach(grouped, id: \.0) { category, items in
                Section(category.title) {
                    ForEach(items) { suggestion in
                        NavigationLink(value: OnboardingRoute.instance(suggestion.host)) {
                            InstanceRow(suggestion: suggestion, info: previews.infos[suggestion.host])
                        }
                    }
                }
            }
        }
        .navigationTitle("Choose an instance")
        .task { await previews.load(using: model.connector) }
    }
}

private struct InstanceRow: View {
    let suggestion: SuggestedInstance
    let info: InstanceInfo?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarView(url: info?.iconURL, name: info?.name ?? suggestion.host, size: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(info?.name ?? suggestion.host)
                    .font(.headline)
                Text(suggestion.host)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(suggestion.blurb)
                    .font(.subheadline)
                HStack(spacing: 8) {
                    if let info {
                        RegistrationBadge(mode: info.registrationMode)
                        if let active = info.activeUsersMonth {
                            HStack(spacing: 4) {
                                Image(systemName: "person.2")
                                Text("\(active.compact) monthly")
                            }
                        }
                    } else {
                        ProgressView().controlSize(.mini)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct RegistrationBadge: View {
    let mode: RegistrationMode

    var body: some View {
        if let title {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                Text(title)
            }
            .fixedSize()
        }
    }

    private var title: LocalizedStringKey? {
        switch mode {
        case .open: "Open sign-up"
        case .requireApplication: "Application needed"
        case .requireInvitation: "Invite needed"
        case .closed: "Sign-up closed"
        case .unknown: nil
        }
    }

    private var systemImage: String {
        switch mode {
        case .open: "door.left.hand.open"
        case .requireApplication: "envelope.open"
        case .requireInvitation: "ticket"
        case .closed: "lock"
        case .unknown: "questionmark"
        }
    }
}

extension SuggestedInstance.Category {
    var title: LocalizedStringKey {
        switch self {
        case .general: "General"
        case .tech: "Technology"
        case .regional: "Regional"
        case .interest: "Interests"
        }
    }
}
