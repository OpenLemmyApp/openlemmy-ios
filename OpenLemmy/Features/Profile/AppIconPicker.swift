import SwiftUI
import UIKit

/// The app's home-screen icons. The names match the alternate icons listed in
/// project.yml (ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES) and the files in
/// Resources/AlternateIcons, both made by design/make_icon.py.
enum AppIconChoice: String, CaseIterable, Identifiable {
    case standard = "Default"
    case night = "Night", purple = "Purple", green = "Green", orange = "Orange", pink = "Pink"
    case rainbow = "Rainbow", progressPride = "ProgressPride", trans = "Trans"
    case wink = "Wink", sleepy = "Sleepy", hurt = "Hurt", terminal = "Terminal", amber = "Amber"

    var id: String { rawValue }

    /// What `setAlternateIconName` takes; nil is the main icon.
    var iconName: String? { self == .standard ? nil : "AppIcon-\(rawValue)" }

    var preview: String { "IconPreview-\(rawValue)" }
    /// The icon's lemming without its background, for the app-switcher cover.
    var coverMark: String { "CoverMark-\(rawValue)" }

    var title: LocalizedStringKey {
        switch self {
        case .standard: "Blue"
        case .night: "Night"
        case .purple: "Purple"
        case .green: "Green"
        case .orange: "Orange"
        case .pink: "Pink"
        case .rainbow: "Rainbow"
        case .progressPride: "Progress Pride"
        case .trans: "Transgender"
        case .wink: "Wink"
        case .sleepy: "Sleepy"
        case .hurt: "Bumped"
        case .terminal: "Terminal"
        case .amber: "Amber"
        }
    }

    static let colours: [AppIconChoice] = [.standard, .night, .purple, .green, .orange, .pink]
    static let pride: [AppIconChoice] = [.rainbow, .progressPride, .trans]
    static let fun: [AppIconChoice] = [.wink, .sleepy, .hurt, .terminal, .amber]

    @MainActor
    static var current: AppIconChoice {
        let name = UIApplication.shared.alternateIconName
        return allCases.first { $0.iconName == name } ?? .standard
    }
}

/// Lets the person pick the icon on their home screen.
struct AppIconPicker: View {
    @State private var selected = AppIconChoice.current
    @State private var error: String?

    private let columns = [GridItem(.adaptive(minimum: 82), spacing: 16)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                section("Colours", AppIconChoice.colours)
                section("Pride", AppIconChoice.pride)
                section("Just for fun", AppIconChoice.fun)
                Text("iOS shows a short notice when the icon changes. In dark mode and with tinted icons, iOS adjusts the colours itself.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
        .navigationTitle("App icon")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Couldn't change the icon", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private func section(_ title: LocalizedStringKey, _ choices: [AppIconChoice]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(choices) { choice in
                    Button { pick(choice) } label: {
                        VStack(spacing: 6) {
                            Image(choice.preview)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 72, height: 72)
                                .padding(4)
                                .overlay {
                                    // A ring rather than a tick: the accent may be white.
                                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                                        .strokeBorder(Color.primary, lineWidth: selected == choice ? 3 : 0)
                                }
                            Text(choice.title)
                                .font(.caption)
                                .lineLimit(1)
                                .foregroundStyle(selected == choice ? .primary : .secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected == choice ? .isSelected : [])
                }
            }
        }
    }

    private func pick(_ choice: AppIconChoice) {
        guard choice != selected, UIApplication.shared.supportsAlternateIcons else { return }
        Task {
            do {
                try await UIApplication.shared.setAlternateIconName(choice.iconName)
                selected = choice
            } catch {
                self.error = error.shownMessage
            }
        }
    }
}
