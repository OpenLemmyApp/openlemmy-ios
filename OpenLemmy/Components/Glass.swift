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
    var size: CGFloat = 44
    let action: () -> Void

    init(_ label: LocalizedStringKey, systemImage: String, size: CGFloat = 44, action: @escaping () -> Void) {
        self.label = label
        self.systemImage = systemImage
        self.size = size
        self.action = action
    }

    var body: some View {
        GlassCircleButton(label, size: size, action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.39, weight: .semibold))
        }
    }
}

/// A round glass button around any drawing.
struct GlassCircleButton<Content: View>: View {
    let label: LocalizedStringKey
    let size: CGFloat
    let action: () -> Void
    @ViewBuilder let content: () -> Content

    init(_ label: LocalizedStringKey, size: CGFloat = 44, action: @escaping () -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.label = label
        self.size = size
        self.action = action
        self.content = content
    }

    var body: some View {
        Button(action: action) {
            content()
                .foregroundStyle(.primary)
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassBackground(in: Circle())
        .accessibilityLabel(label)
    }
}

/// Three lines with more air between them than the system symbol has.
struct MenuGlyph: View {
    var body: some View {
        VStack(spacing: 4.5) {
            ForEach(0..<3, id: \.self) { _ in
                // An explicit color: on glass a plain shape is drawn faded.
                Capsule().fill(Color(.label)).frame(width: 18, height: 2)
            }
        }
        .accessibilityHidden(true)
    }
}

extension View {
    /// For pages whose banner runs under the status bar: once the list has scrolled past
    /// `offset` points, a fade appears behind the status bar and the floating buttons, so
    /// text scrolling under them stays out of the way.
    func topFade(after offset: CGFloat) -> some View {
        modifier(TopFade(threshold: offset))
    }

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

private struct TopFade: ViewModifier {
    let threshold: CGFloat
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top > threshold
            } action: { _, shown in
                withAnimation(.easeOut(duration: 0.2)) { isShown = shown }
            }
            .overlay(alignment: .top) {
                LinearGradient(
                    stops: [
                        .init(color: Color(.systemBackground), location: 0),
                        .init(color: Color(.systemBackground).opacity(0.95), location: 0.55),
                        .init(color: Color(.systemBackground).opacity(0), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
                .frame(height: 116)
                .ignoresSafeArea(edges: .top)
                .opacity(isShown ? 1 : 0)
                .allowsHitTesting(false)
            }
    }
}
