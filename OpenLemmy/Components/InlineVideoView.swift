import AVFoundation
import AVKit
import SwiftUI
import OpenLemmyKit

/// A video in a post that plays inside the app.
///
/// Nothing loads until it is tapped, and it starts muted. The file then comes through `VideoStore`, so it uses
/// the app's network setting, and the player only gets the downloaded local file.
struct InlineVideoView: View {
    let url: URL
    let thumbnail: URL?
    var aspectRatio: CGFloat?
    /// For a page that wraps a video (RedGifs): finds the file's address when play is tapped.
    var findFile: (@Sendable () async throws -> URL)?
    /// In a list: a tap on the still (not the play button) opens the post's media view.
    var onOpen: (() -> Void)?

    @Environment(\.openURL) private var openURL
    @State private var step: Step = .idle
    @State private var player: AVPlayer?
    @State private var naturalRatio: CGFloat?
    @State private var loading: Task<Void, Never>?

    private enum Step: Equatable {
        case idle
        case loading(Double)
        case ready
        case failed(String)
    }

    private var ratio: CGFloat { naturalRatio ?? aspectRatio ?? 16 / 9 }

    var body: some View {
        ZStack {
            Color.black
            switch step {
            case .ready:
                if let player {
                    VideoPlayer(player: player)
                }
            case .idle:
                if let onOpen {
                    poster
                        .contentShape(Rectangle())
                        .onTapGesture(perform: onOpen)
                } else {
                    poster
                }
                Button(action: start) {
                    Image(systemName: "play.fill")
                        .font(.title)
                        .foregroundStyle(.white)
                        .frame(width: 64, height: 64)
                        .background(.black.opacity(0.55), in: Circle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Play video")
            case let .loading(fraction):
                poster.opacity(0.5)
                VStack(spacing: 10) {
                    ProgressView()
                        .tint(.white)
                    Text(fraction, format: .percent.precision(.fractionLength(0)))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white)
                    Button("Cancel", action: cancel)
                        .buttonStyle(.borderless)
                        .foregroundStyle(.white)
                        .font(.subheadline.bold())
                }
                .padding(14)
                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
            case let .failed(message):
                VStack(spacing: 10) {
                    Text(message)
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                    Button("Open in browser") { openURL(url) }
                        .buttonStyle(.borderless)
                        .font(.subheadline.bold())
                }
                .padding()
            }
        }
        .aspectRatio(ratio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(alignment: .bottomLeading) {
            if step == .idle {
                Label(url.host() ?? "", systemImage: "play.rectangle.fill")
                    .font(.caption2.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.55), in: Capsule())
                    .padding(8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: 520)
        .onDisappear {
            player?.pause()
        }
    }

    private var poster: some View {
        RemoteImage(url: thumbnail, maxSize: 700) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit()
            }
        }
    }

    private func start() {
        step = .loading(0)
        loading = Task {
            do {
                let source = try await findFile?() ?? url
                guard !Task.isCancelled else { return }
                let file = try await VideoStore.shared.file(for: source) { fraction in
                    Task { @MainActor in
                        if case .loading = step { step = .loading(fraction) }
                    }
                }
                guard !Task.isCancelled else { return }
                // Only ever a downloaded file: the player would make its own requests otherwise.
                guard file.isFileURL else { return }
                let asset = AVURLAsset(url: file)
                guard try await asset.load(.isPlayable) else {
                    step = .failed(String(localized: "This video can't be played here."))
                    return
                }
                if let track = try await asset.loadTracks(withMediaType: .video).first {
                    let (size, transform) = try await track.load(.naturalSize, .preferredTransform)
                    let shown = size.applying(transform)
                    if shown.width != 0, shown.height != 0 {
                        naturalRatio = abs(shown.width / shown.height)
                    }
                }
                // Starts muted, and never stops music that is already playing.
                try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .moviePlayback)
                let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
                player.isMuted = true
                self.player = player
                step = .ready
                player.play()
            } catch is CancellationError {
                step = .idle
            } catch VideoStore.Failure.tooLarge {
                step = .failed(String(localized: "This video is too large to play here."))
            } catch {
                guard !Task.isCancelled else { return }
                step = .failed(String(localized: "The video couldn't be loaded."))
            }
        }
    }

    private func cancel() {
        loading?.cancel()
        loading = nil
        step = .idle
    }
}
