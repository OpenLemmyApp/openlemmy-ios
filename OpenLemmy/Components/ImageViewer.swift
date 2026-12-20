import SwiftUI
import OpenLemmyKit

/// A picture on a black screen of its own: pinch or double-tap to zoom, drag to look
/// around a zoomed picture, pull down (when not zoomed) or tap ✕ to close. A single tap
/// hides and shows the buttons.
struct ImageViewer: View {
    let url: URL
    var altText: String?

    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @State private var scale: CGFloat = 1
    @State private var scaleAtStart: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var offsetAtStart: CGSize = .zero
    /// The picture's size on screen before zooming.
    @State private var fitted: CGSize = .zero
    @State private var showsButtons = true
    @State private var isSaving = false
    @State private var notice: String?

    private static let maxScale: CGFloat = 5
    private static let doubleTapScale: CGFloat = 2.5

    var body: some View {
        GeometryReader { geometry in
            let screen = geometry.size
            RemoteImage(url: url, maxSize: 1600, animated: app.display.playsAnimations, approved: true) { phase in
                switch phase {
                case let .success(image):
                    image
                        .resizable()
                        .scaledToFit()
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { fitted = $0 }
                case .failure:
                    Label("Couldn't load the picture", systemImage: "photo")
                        .foregroundStyle(.white)
                default:
                    ProgressView().tint(.white)
                }
            }
            .frame(width: screen.width, height: screen.height)
            .scaleEffect(scale)
            .offset(offset)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(altText ?? String(localized: "Picture"))
            .accessibilityAddTraits(.isImage)
            .contentShape(Rectangle())
            .gesture(magnify(in: screen))
            // Dragging moves a zoomed picture; unzoomed, the pull down closes the viewer.
            .gesture(pan(in: screen), isEnabled: scale > 1)
            .onTapGesture(count: 2) { location in toggleZoom(at: location, in: screen) }
            .onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { showsButtons.toggle() } }
        }
        .ignoresSafeArea()
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .top) {
            if showsButtons {
                HStack {
                    GlassIconButton("Close", systemImage: "xmark") { dismiss() }
                    Spacer()
                    GlassCircleButton("Save to Photos", size: 44, action: save) {
                        if isSaving {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.down.to.line")
                                .font(.system(size: 17, weight: .semibold))
                        }
                    }
                    .disabled(isSaving)
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassBackground(in: Circle())
                    .accessibilityLabel("Share")
                }
                .padding(.horizontal, 16)
                .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if let notice {
                NoticeCapsule(text: notice)
                    .padding(.bottom, 24)
                    .transition(.opacity)
                    .task(id: notice) {
                        try? await Task.sleep(for: .seconds(2.2))
                        self.notice = nil
                    }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: notice)
        .environment(\.colorScheme, .dark)
        .statusBarHidden(!showsButtons)
        .persistentSystemOverlays(showsButtons ? .automatic : .hidden)
    }

    // MARK: Zooming

    private func save() {
        isSaving = true
        Task {
            do {
                try await MediaSaver.saveImage(from: url)
                notice = String(localized: "Saved to Photos")
            } catch {
                notice = (error as? LocalizedError)?.errorDescription ?? String(localized: "Couldn't save")
            }
            isSaving = false
        }
    }

    private func magnify(in screen: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                // A little below 1 while pinching, so it feels elastic; it springs back.
                scale = min(max(scaleAtStart * value.magnification, 0.8), Self.maxScale)
            }
            .onEnded { _ in
                withAnimation(.snappy) {
                    if scale <= 1 {
                        scale = 1
                        offset = .zero
                    } else {
                        offset = clamped(offset, scale: scale, in: screen)
                    }
                }
                scaleAtStart = scale
                offsetAtStart = offset
            }
    }

    private func pan(in screen: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                offset = CGSize(width: offsetAtStart.width + value.translation.width,
                                height: offsetAtStart.height + value.translation.height)
            }
            .onEnded { _ in
                withAnimation(.snappy) { offset = clamped(offset, scale: scale, in: screen) }
                offsetAtStart = offset
            }
    }

    /// Zooms in on the tapped spot, or back out.
    private func toggleZoom(at location: CGPoint, in screen: CGSize) {
        withAnimation(.snappy) {
            if scale > 1 {
                scale = 1
                offset = .zero
            } else {
                scale = Self.doubleTapScale
                // Keep the tapped spot under the finger.
                let fromCenter = CGSize(width: location.x - screen.width / 2, height: location.y - screen.height / 2)
                offset = clamped(CGSize(width: -fromCenter.width * (scale - 1), height: -fromCenter.height * (scale - 1)),
                                 scale: scale, in: screen)
            }
        }
        scaleAtStart = scale
        offsetAtStart = offset
    }

    /// No further than the zoomed picture's edges.
    private func clamped(_ offset: CGSize, scale: CGFloat, in screen: CGSize) -> CGSize {
        let size = fitted == .zero ? screen : fitted
        let maxX = max(0, (size.width * scale - screen.width) / 2)
        let maxY = max(0, (size.height * scale - screen.height) / 2)
        return CGSize(width: min(max(offset.width, -maxX), maxX),
                      height: min(max(offset.height, -maxY), maxY))
    }
}

/// Opens a picture in `ImageViewer`, from anywhere below a view with `imageViewer()`.
struct ImageOpener {
    var open: ((URL, String?) -> Void)?
    /// Pictures marked with this zoom out of their place into the viewer.
    var namespace: Namespace.ID?
}

extension EnvironmentValues {
    @Entry var imageOpener = ImageOpener()
}

private struct OpenedImage: Identifiable {
    let url: URL
    let altText: String?
    var id: URL { url }
}

private struct ImageViewerPresenter: ViewModifier {
    @State private var opened: OpenedImage?
    @Namespace private var zoom

    func body(content: Content) -> some View {
        content
            .environment(\.imageOpener, ImageOpener(open: { url, alt in opened = OpenedImage(url: url, altText: alt) },
                                                    namespace: zoom))
            .fullScreenCover(item: $opened) { image in
                ImageViewer(url: image.url, altText: image.altText)
                    .navigationTransition(.zoom(sourceID: image.url, in: zoom))
            }
    }
}

extension View {
    /// Lets pictures below open full screen. Sheets need their own: a sheet that is up
    /// covers whatever presents from beneath it.
    func imageViewer() -> some View {
        modifier(ImageViewerPresenter())
    }

    /// Makes a loaded picture open full screen when tapped, if something below presents it.
    func opensFullScreen(_ url: URL, altText: String?, opener: ImageOpener) -> some View {
        modifier(OpensFullScreen(url: url, altText: altText, opener: opener))
    }
}

private struct OpensFullScreen: ViewModifier {
    let url: URL
    let altText: String?
    let opener: ImageOpener

    func body(content: Content) -> some View {
        if let open = opener.open {
            Group {
                if let namespace = opener.namespace {
                    content.matchedTransitionSource(id: url, in: namespace)
                } else {
                    content
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { open(url, altText) }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Opens the picture full screen")
        } else {
            content
        }
    }
}

/// A short message in a capsule, shown for a moment.
struct NoticeCapsule: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .glassBackground(in: Capsule())
            .padding(.horizontal, 24)
            .accessibilityAddTraits(.updatesFrequently)
            .onAppear { UIAccessibility.post(notification: .announcement, argument: text) }
    }
}
