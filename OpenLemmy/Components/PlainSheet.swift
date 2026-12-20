import SwiftUI
import UIKit

extension Color {
    /// Pure black in dark mode and white in light mode, even in a sheet, where the system
    /// background turns grey.
    static let plainBackground = Color(UIColor { $0.userInterfaceStyle == .dark ? .black : .white })
}

extension View {
    /// A sheet on plain black (white in light mode) instead of glass. Lists and forms inside
    /// it get the same colours as a full screen: black behind, grey rows.
    func plainSheet() -> some View {
        appAccent()
            .presentationBackground(Color.plainBackground)
            .background(BaseInterfaceLevel().frame(width: 0, height: 0))
    }
}

/// Sheets are drawn "elevated", which turns every system background a shade lighter. This
/// sets the sheet back to the base level, so black stays black.
private struct BaseInterfaceLevel: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            apply()
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            apply()
        }

        private func apply() {
            var top: UIViewController = self
            while let parent = top.parent { top = parent }
            // Reading an override that was never set traps, so ask whether it is set first.
            if !top.traitOverrides.contains(UITraitUserInterfaceLevel.self) {
                top.traitOverrides.userInterfaceLevel = .base
            }
        }
    }
}
