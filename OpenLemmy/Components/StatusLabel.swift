import SwiftUI

/// An icon with a short text next to it. A plain `Label` in a list row puts the text in the
/// row's text column, far from its icon.
struct StatusLabel: View {
    private let title: Text
    private let systemImage: String

    init(_ title: LocalizedStringKey, systemImage: String) {
        self.title = Text(title)
        self.systemImage = systemImage
    }

    init(verbatim title: String, systemImage: String) {
        self.title = Text(verbatim: title)
        self.systemImage = systemImage
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
            title
        }
        .accessibilityElement(children: .combine)
    }
}
