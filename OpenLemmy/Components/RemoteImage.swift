import SwiftUI
import OpenLemmyKit

/// The app's stand-in for `AsyncImage`: pictures come through `ImagePipeline`, so they use
/// the app's network setting, are kept between screens and are decoded at the shown size.
/// With `animated`, GIFs and other moving pictures play, unless Reduce Motion is on.
struct RemoteImage<Content: View>: View {
    let url: URL?
    /// The longest side the picture is shown at, in points. Nil keeps it full size.
    let maxSize: CGFloat?
    var animated = false
    /// Loads even with pictures from other sites turned off: the person asked for this one.
    var approved = false
    private let content: (AsyncImagePhase) -> Content

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loaded: LoadedImage?
    @State private var failure: (any Error)?
    @State private var loadedURL: URL?
    @Environment(AppModel.self) private var app
    @AppStorage(PrivacyPrefs.externalImagesKey) private var loadsExternal = true
    /// Tapped "Load picture" for this one.
    @State private var allowedURL: URL?

    /// With pictures from other sites turned off, those wait for a tap. Large pictures
    /// offer the button; small ones (avatars, icons) just keep their placeholder.
    private var waitsForTap: Bool {
        guard !loadsExternal, !approved, let url, allowedURL != url, current == nil else { return false }
        return !Self.isOnInstance(url, instance: app.instance?.host)
    }

    static func isOnInstance(_ url: URL, instance: String?) -> Bool {
        guard let host = url.host()?.lowercased(), let instance = instance?.lowercased() else { return false }
        return host == instance || host.hasSuffix("." + instance)
    }

    init(url: URL?, maxSize: CGFloat? = nil, animated: Bool = false, approved: Bool = false,
         @ViewBuilder content: @escaping (AsyncImagePhase) -> Content) {
        self.url = url
        self.maxSize = maxSize
        self.animated = animated
        self.approved = approved
        self.content = content
    }

    init<I: View, P: View>(
        url: URL?, maxSize: CGFloat? = nil,
        @ViewBuilder content: @escaping (Image) -> I, @ViewBuilder placeholder: @escaping () -> P
    ) where Content == _ConditionalContent<I, P> {
        self.init(url: url, maxSize: maxSize) { phase in
            if let image = phase.image { content(image) } else { placeholder() }
        }
    }

    private var pixels: Int? { maxSize.map { Int(($0 * displayScale).rounded(.up)) } }
    private var plays: Bool { animated && !reduceMotion }

    /// What is already in memory shows at once, so lists don't flash while scrolling.
    private var current: LoadedImage? {
        guard let url else { return nil }
        if loadedURL == url, let loaded { return loaded }
        return ImagePipeline.shared.cached(url, maxPixelSize: pixels, animated: plays)
    }

    var body: some View {
        Group {
            if let image = current, image.isAnimated {
                // Redrawn only while on screen; never faster than the shortest frame needs.
                TimelineView(.animation(minimumInterval: max(image.delays.min() ?? 0.1, 1.0 / 30))) { context in
                    content(.success(Self.image(image.frame(at: context.date.timeIntervalSinceReferenceDate))))
                }
            } else if let image = current {
                content(.success(Self.image(image.cgImage)))
            } else if let failure, loadedURL == url, url != nil {
                content(.failure(failure))
            } else if waitsForTap, let url {
                content(.empty)
                    .overlay {
                        if (maxSize ?? .infinity) >= 200 {
                            // Covers the placeholder's spinner: nothing is loading yet.
                            Color(.secondarySystemBackground)
                            Button {
                                allowedURL = url
                            } label: {
                                Label("Load picture from \(url.host() ?? "")", systemImage: "photo")
                                    .font(.footnote)
                            }
                            .buttonStyle(.bordered)
                            .padding()
                        }
                    }
            } else {
                content(.empty)
            }
        }
        .task(id: TaskKey(url: url, plays: plays, waits: waitsForTap)) {
            guard !waitsForTap else { return }
            guard let url else {
                loaded = nil
                loadedURL = nil
                return
            }
            if let ready = ImagePipeline.shared.cached(url, maxPixelSize: pixels, animated: plays) {
                loaded = ready
                loadedURL = url
                return
            }
            do {
                let image = try await ImagePipeline.shared.image(url, maxPixelSize: pixels, animated: plays)
                guard !Task.isCancelled else { return }
                loaded = image
                failure = nil
            } catch {
                guard !Task.isCancelled else { return }
                loaded = nil
                failure = error
            }
            loadedURL = url
        }
    }

    private struct TaskKey: Hashable {
        let url: URL?
        let plays: Bool
        let waits: Bool
    }

    private static func image(_ cgImage: CGImage) -> Image {
        Image(decorative: cgImage, scale: 1)
    }
}
