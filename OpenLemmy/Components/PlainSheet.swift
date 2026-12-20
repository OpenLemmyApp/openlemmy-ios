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

extension EnvironmentValues {
    /// True inside a sheet that can be pulled between heights, such as the comments sheet.
    @Entry var isInSheet = false
}

extension View {
    /// Pull to refresh, except in a sheet: there pulling down at the top must move the sheet,
    /// and a refresh would catch the pull instead.
    func refreshableOutsideSheets(_ action: @escaping @Sendable () async -> Void) -> some View {
        modifier(SheetAwareRefresh(action: action))
    }

    /// Room above a screen's floating buttons in a sheet, which has no status bar to keep
    /// them clear of its rounded top edge.
    func clearOfSheetEdge() -> some View {
        modifier(SheetEdgeClearance())
    }
}

private struct SheetAwareRefresh: ViewModifier {
    @Environment(\.isInSheet) private var isInSheet
    let action: @Sendable () async -> Void

    func body(content: Content) -> some View {
        if isInSheet { content } else { content.refreshable(action: action) }
    }
}

private struct SheetEdgeClearance: ViewModifier {
    @Environment(\.isInSheet) private var isInSheet

    func body(content: Content) -> some View {
        content.padding(.top, isInSheet ? 18 : 0)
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
