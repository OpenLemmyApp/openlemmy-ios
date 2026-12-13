import SwiftUI

extension View {
    /// Liquid Glass on iOS 26 and later, a frosted material before that.
    @ViewBuilder
    func glassBackground<S: Shape>(in shape: S) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: shape)
        } else {
            self.background(.regularMaterial, in: shape)
        }
    }
}

/// A round glass button with an SF Symbol, used in headers.
struct GlassIconButton: View {
    let systemImage: String
    let label: LocalizedStringKey
    let action: () -> Void

    init(_ label: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) {
        self.label = label
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassBackground(in: Circle())
        .accessibilityLabel(label)
    }
}

extension View {
    /// A header pinned to the top. On iOS 26 content scrolling under it gets the system's
    /// soft edge blur; earlier versions get a plain bar background.
    @ViewBuilder
    func topBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        if #available(iOS 26.0, *) {
            // Not `.scrollEdgeEffectStyle(.hard)`: on iOS 26 its region swallows taps on the
            // content just below the bar (the top half of the feed's menus stopped responding).
            // A fade behind the bar keeps the buttons readable and takes no touches.
            self.safeAreaBar(edge: .top, spacing: 0) {
                bar().background {
                    LinearGradient(
                        stops: [
                            .init(color: Color(.systemBackground), location: 0),
                            .init(color: Color(.systemBackground).opacity(0.9), location: 0.6),
                            .init(color: Color(.systemBackground).opacity(0), location: 1),
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                    .ignoresSafeArea(edges: .top)
                    .allowsHitTesting(false)
                }
            }
        } else {
            self.safeAreaInset(edge: .top, spacing: 0) {
                bar().background(.bar)
            }
        }
    }
}
