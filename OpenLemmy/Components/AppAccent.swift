import SwiftUI
import UIKit

/// The colour buttons, links and highlights use, picked in Settings → App. Empty means the
/// default: white in dark mode, black in light mode, like the tab bar.
enum AppAccent {
    static let key = "app.accentColor"

    static func color(_ hex: String) -> Color {
        uiColor(hex).map(Color.init(uiColor:)) ?? .primary
    }

    /// Text and icons drawn on a fill of the accent colour, such as your own chat bubbles.
    static func onAccent(_ hex: String) -> Color {
        guard let color = uiColor(hex) else { return Color(.systemBackground) }
        return luminance(color) > 0.6 ? .black : .white
    }

    static func uiColor(_ hex: String) -> UIColor? {
        guard hex.count == 6, let value = Int(hex, radix: 16) else { return nil }
        return UIColor(red: CGFloat((value >> 16) & 0xFF) / 255,
                       green: CGFloat((value >> 8) & 0xFF) / 255,
                       blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    static func hex(_ color: Color) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "%02X%02X%02X", byte(r), byte(g), byte(b))
    }

    static func luminance(_ color: UIColor) -> CGFloat {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return 0.299 * r + 0.587 * g + 0.114 * b
    }
}

private struct AppAccentTint: ViewModifier {
    @AppStorage(AppAccent.key) private var hex = ""

    func body(content: Content) -> some View {
        content
            .tint(AppAccent.color(hex))
            .toggleStyle(AccentSwitchStyle(tint: switchTint))
    }

    /// A switch tinted white would hide its knob, so light accents leave switches green.
    private var switchTint: Color {
        guard let color = AppAccent.uiColor(hex), AppAccent.luminance(color) < 0.8 else { return .green }
        return Color(uiColor: color)
    }
}

private struct AccentSwitchStyle: ToggleStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration)
            .toggleStyle(.switch)
            .tint(tint)
    }
}

/// A filled button in the accent colour, with its text black or white so it reads on any
/// accent. The system style keeps the text white, which vanishes on the default white.
struct AccentProminentButtonStyle: PrimitiveButtonStyle {
    @AppStorage(AppAccent.key) private var hex = ""
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        Button(configuration)
            .buttonStyle(.borderedProminent)
            .foregroundStyle(textColor)
    }

    private var textColor: Color {
        // The default accent is white in dark mode and black in light mode.
        if AppAccent.uiColor(hex) == nil { return colorScheme == .dark ? .black : .white }
        return AppAccent.onAccent(hex)
    }
}

extension PrimitiveButtonStyle where Self == AccentProminentButtonStyle {
    /// `.borderedProminent` with text that reads on the accent colour.
    static var accentProminent: AccentProminentButtonStyle { AccentProminentButtonStyle() }
}

extension View {
    /// Tints this view with the accent colour picked in the app's settings.
    func appAccent() -> some View {
        modifier(AppAccentTint())
    }
}
