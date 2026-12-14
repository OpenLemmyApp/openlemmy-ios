import SwiftUI
import OpenLemmyKit

/// Lemmy's delete only hides; "Delete and erase" also overwrites the text first.
/// With "Always erase" on in Settings, Delete always erases.
@MainActor
enum DeleteChoices {
    static let alwaysEraseKey = "privacy.alwaysErase"

    /// The buttons of a delete question. `onDelete` gets whether to erase too.
    @ViewBuilder
    static func buttons(alwaysErase: Bool, onDelete: @escaping @MainActor (_ erase: Bool) -> Void) -> some View {
        if alwaysErase {
            Button("Delete and erase", role: .destructive) { onDelete(true) }
        } else {
            Button("Delete", role: .destructive) { onDelete(false) }
            Button("Delete and erase", role: .destructive) { onDelete(true) }
        }
    }

    static func message(alwaysErase: Bool) -> Text {
        if alwaysErase {
            Text("The text is replaced with “\(Erased.placeholder)” before deleting, so the server keeps nothing readable. Other instances may keep a copy for a while.")
        } else {
            Text("Delete hides it; you can restore it from Recently deleted. Delete and erase also replaces the text with “\(Erased.placeholder)” for good.")
        }
    }
}

/// A small "working" capsule over a screen while a slow request runs.
struct WorkingBadge: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
            Text(title).font(.subheadline.weight(.medium))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .glassBackground(in: Capsule())
        .accessibilityElement(children: .combine)
    }
}
