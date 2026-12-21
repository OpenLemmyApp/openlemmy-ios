import SwiftUI
import UIKit
import OpenLemmyKit

/// Holding the You tab opens a list of saved accounts over it. Sliding the finger up the
/// list picks one and letting go switches to it, without lifting in between. Letting go
/// on the tab itself leaves the list open for a tap.
@MainActor @Observable
final class AccountSwitcher {
    /// "Add account" has no account behind it.
    static let addRowID = "add-account"

    var isShown = false
    /// From the bottom of the screen to the top of the tab bar, so the list sits over it.
    var barGap: CGFloat = 100
    /// The row under the finger.
    var highlighted: String?
    /// Where each row is, in window points, to know which one the finger is over.
    var rowFrames: [String: CGRect] = [:]

    private let selection = UISelectionFeedbackGenerator()

    func open(barGap: CGFloat) {
        self.barGap = barGap
        highlighted = nil
        isShown = true
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        selection.prepare()
    }

    func close() {
        isShown = false
        highlighted = nil
    }

    func track(_ point: CGPoint) {
        let row = rowFrames.first { $0.value.contains(point) }?.key
        guard row != highlighted else { return }
        highlighted = row
        if row != nil { selection.selectionChanged() }
    }
}

/// The list itself, over the You tab.
struct AccountSwitcherMenu: View {
    @Environment(AppModel.self) private var app
    @Bindable var switcher: AccountSwitcher
    let onPick: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            row(id: AccountSwitcher.addRowID) {
                Image(systemName: "plus")
                    .font(.body.weight(.medium))
                    .frame(width: 28, height: 28)
                Text("Add account")
            }
            ForEach(app.accounts.accounts) { account in
                row(id: account.id) {
                    if account.isGuest {
                        Image(systemName: "person.crop.circle")
                            .font(.system(size: 24))
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                    } else {
                        AvatarView(url: account.avatarURL, name: account.username ?? account.host, size: 28)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(account.shownName)
                            .lineLimit(1)
                        Text(account.shownPlace)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    if account.id == app.activeAccount?.id {
                        Image(systemName: "checkmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.tint)
                            .accessibilityLabel("Current account")
                    }
                }
            }
        }
        .padding(6)
        .frame(width: 250)
        .modifier(SwitcherBackground())
        .onDisappear { switcher.rowFrames = [:] }
    }

    private func row<Content: View>(id: String, @ViewBuilder content: () -> Content) -> some View {
        Button { onPick(id) } label: {
            HStack(spacing: 10) { content() }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    if switcher.highlighted == id {
                        Capsule().fill(.primary.opacity(0.14))
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { switcher.rowFrames[id] = $0 }
    }
}

private struct SwitcherBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26))
        } else {
            content.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26))
        }
    }
}

/// Finds the tab bar SwiftUI made and listens for a long press on its You item.
struct TabBarLongPress: UIViewRepresentable {
    /// The You tab's title, as the tab bar shows it.
    let itemTitle: String
    /// Given how far the tab bar's top is from the bottom of the window.
    let onBegin: (CGFloat) -> Void
    let onMove: (CGPoint) -> Void
    let onEnd: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> FinderView {
        let view = FinderView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: FinderView, context: Context) {
        context.coordinator.parent = self
        view.attach()
    }

    final class FinderView: UIView {
        weak var coordinator: Coordinator?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isHidden = true
        }

        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attach()
        }

        func attach() {
            guard let window, let coordinator else { return }
            // The tab bar is built after this view; look again shortly if it isn't there yet.
            if let bar = Self.tabBar(in: window) {
                coordinator.install(on: bar)
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.attach() }
            }
        }

        static func tabBar(in view: UIView) -> UITabBar? {
            if let bar = view as? UITabBar { return bar }
            for sub in view.subviews {
                if let bar = tabBar(in: sub) { return bar }
            }
            return nil
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: TabBarLongPress?
        private weak var bar: UITabBar?
        private var press: UILongPressGestureRecognizer?

        func install(on bar: UITabBar) {
            guard self.bar !== bar else { return }
            if let press { press.view?.removeGestureRecognizer(press) }
            let press = UILongPressGestureRecognizer(target: self, action: #selector(pressed(_:)))
            press.minimumPressDuration = 0.35
            press.delegate = self
            bar.addGestureRecognizer(press)
            self.press = press
            self.bar = bar
        }

        @objc private func pressed(_ press: UILongPressGestureRecognizer) {
            guard let parent else { return }
            let point = press.location(in: nil)
            switch press.state {
            case .began:
                let window = press.view?.window
                let top = bar.map { $0.convert($0.bounds, to: nil).minY } ?? 0
                parent.onBegin((window?.bounds.height ?? 0) - top)
            case .changed: parent.onMove(point)
            case .ended: parent.onEnd(point)
            case .cancelled, .failed: parent.onEnd(.init(x: -1, y: -1))
            default: break
            }
        }

        /// Only on the You item.
        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let bar, let parent else { return false }
            let point = gesture.location(in: bar)
            let items = itemFrames(titled: parent.itemTitle, in: bar)
            if !items.isEmpty {
                return items.contains { $0.insetBy(dx: -8, dy: -8).contains(point) }
            }
            // Without a matching item, the You tab is the last third of the bar.
            return point.x > bar.bounds.width * 0.62
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        /// The shown items whose spoken name starts with the tab's title (a badge may follow
        /// it). The bar keeps more than one copy of some items, some of them hidden or
        /// elsewhere, so every visible one counts.
        private func itemFrames(titled title: String, in bar: UITabBar) -> [CGRect] {
            var found: [CGRect] = []
            func walk(_ view: UIView) {
                guard !view.isHidden, view.alpha > 0.01 else { return }
                if view is UIControl, let label = view.accessibilityLabel, label.hasPrefix(title),
                   view.bounds.width < bar.bounds.width * 0.6 {
                    found.append(view.convert(view.bounds, to: bar))
                    return
                }
                view.subviews.forEach(walk)
            }
            walk(bar)
            return found
        }
    }
}

/// The signed-in person's picture, round, sized for the tab bar, or their initial on a
/// colour when they have none. Drawn with its own colours; ringed when the tab is selected.
@MainActor
enum TabAvatar {
    static func image(picture: CGImage?, name: String, selected: Bool, scale: CGFloat) -> UIImage? {
        let side: CGFloat = 28
        let inner = selected ? side - 5 : side
        let view = ZStack {
            Group {
                if let picture {
                    Image(decorative: picture, scale: 1).resizable().scaledToFill()
                } else {
                    ZStack {
                        Circle().fill(AvatarView.tint(for: name).gradient)
                        Text(name.prefix(1).uppercased())
                            .font(.system(size: inner * 0.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                    }
                }
            }
            .frame(width: inner, height: inner)
            .clipShape(Circle())
            if selected {
                Circle().strokeBorder(Color.white, lineWidth: 1.5)
            }
        }
        .frame(width: side, height: side)
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        return renderer.uiImage?.withRenderingMode(.alwaysOriginal)
    }
}

extension Account {
    /// Browsing without an account is called incognito: it isn't an account on that instance.
    var shownName: String { username ?? String(localized: "Incognito") }
    /// The instance for an account; for incognito browsing, that there is no account.
    var shownPlace: String { isGuest ? String(localized: "No account") : host }
}
