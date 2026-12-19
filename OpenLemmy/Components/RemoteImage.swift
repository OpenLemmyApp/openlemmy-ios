import SwiftUI
import OpenLemmyKit

/// The app's stand-in for `AsyncImage`: pictures come through `ImagePipeline`, so they use
/// the app's network setting, are kept between screens and are decoded at the shown size.
struct RemoteImage<Content: View>: View {
    let url: URL?
    /// The longest side the picture is shown at, in points. Nil keeps it full size.
    let maxSize: CGFloat?
    private let content: (AsyncImagePhase) -> Content

    @Environment(\.displayScale) private var displayScale
    @State private var phase: AsyncImagePhase = .empty
    @State private var phaseURL: URL?

    init(url: URL?, maxSize: CGFloat? = nil, @ViewBuilder content: @escaping (AsyncImagePhase) -> Content) {
        self.url = url
        self.maxSize = maxSize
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

    /// What is already in memory shows at once, so lists don't flash while scrolling.
    private var current: AsyncImagePhase {
        if phaseURL == url, url != nil { return phase }
        if let url, let image = ImagePipeline.shared.cached(url, maxPixelSize: pixels) {
            return .success(Self.image(image))
        }
        return .empty
    }

    var body: some View {
        content(current)
            .task(id: url) {
                guard let url else {
                    phase = .empty
                    phaseURL = nil
                    return
                }
                if ImagePipeline.shared.cached(url, maxPixelSize: pixels) != nil { return }
                do {
                    let image = try await ImagePipeline.shared.image(url, maxPixelSize: pixels)
                    guard !Task.isCancelled else { return }
                    phase = .success(Self.image(image))
                } catch {
                    guard !Task.isCancelled else { return }
                    phase = .failure(error)
                }
                phaseURL = url
            }
    }

    private static func image(_ loaded: LoadedImage) -> Image {
        Image(decorative: loaded.cgImage, scale: 1)
    }
}
