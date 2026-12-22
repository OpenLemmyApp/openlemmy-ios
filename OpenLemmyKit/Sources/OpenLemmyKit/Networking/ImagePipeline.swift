import Foundation
import ImageIO

/// A decoded picture. `CGImage` is immutable, so it is safe to hand between threads.
public final class LoadedImage: @unchecked Sendable {
    /// The first frame, or the only one.
    public let cgImage: CGImage
    /// Every frame of a moving picture with how long each shows, in seconds; empty for a still one.
    public let frames: [CGImage]
    public let delays: [Double]
    public var pixelSize: CGSize { CGSize(width: cgImage.width, height: cgImage.height) }
    public var isAnimated: Bool { frames.count > 1 }
    /// One loop, in seconds.
    public var duration: Double { delays.reduce(0, +) }

    init(_ cgImage: CGImage) {
        self.cgImage = cgImage
        frames = []
        delays = []
    }

    init(frames: [CGImage], delays: [Double]) {
        cgImage = frames[0]
        self.frames = frames
        self.delays = delays
    }

    /// The frame to show `time` seconds after the picture started.
    public func frame(at time: Double) -> CGImage {
        guard isAnimated, duration > 0 else { return cgImage }
        var left = time.truncatingRemainder(dividingBy: duration)
        for (index, delay) in delays.enumerated() {
            if left < delay { return frames[index] }
            left -= delay
        }
        return frames[frames.count - 1]
    }

    var cost: Int {
        (frames.isEmpty ? [cgImage] : frames).reduce(0) { $0 + $1.bytesPerRow * $1.height }
    }
}

/// Loads every picture the app shows: avatars, thumbnails, post images, emojis.
///
/// It goes through a session made from the app's `NetworkConfiguration`, like the API, so
/// a proxy such as Tor covers pictures too. Pictures come from many hosts, so the session
/// keeps no cookies and sends no login token. Downloads are kept on disk; decoded pictures,
/// shrunk to the size they are shown at, are kept in memory while there is room.
public final class ImagePipeline: @unchecked Sendable {
    public enum Failure: Error, Equatable {
        case notAPicture
        case tooLarge
        case http(Int)
        case unsupportedAddress
    }

    /// The pipeline the app's views use. `configure` replaces it, before anything is shown.
    nonisolated(unsafe) public private(set) static var shared = ImagePipeline(network: .direct)

    public static func configure(_ network: NetworkConfiguration) {
        shared.invalidate()
        shared = ImagePipeline(network: network)
    }

    /// Larger files are not downloaded in full.
    static let maxBytes = 40 * 1024 * 1024

    private let session: URLSession
    private let memory = NSCache<NSString, LoadedImage>()
    private let lock = NSLock()
    private var running: [String: Task<LoadedImage, any Error>] = [:]

    public convenience init(network: NetworkConfiguration) {
        self.init(session: network.makeImageSession())
    }

    /// Cancels downloads in flight; used when the app switches network.
    public func invalidate() {
        session.invalidateAndCancel()
    }

    init(session: URLSession) {
        self.session = session
        memory.totalCostLimit = 150 * 1024 * 1024
    }

    /// Already decoded at this size, without waiting.
    public func cached(_ url: URL, maxPixelSize: Int? = nil, animated: Bool = false) -> LoadedImage? {
        memory.object(forKey: Self.key(url, maxPixelSize, animated) as NSString)
    }

    /// The picture at `url`, shrunk so its longer side is at most `maxPixelSize` pixels.
    /// With `animated`, a GIF or other moving picture comes with all its frames.
    /// Several views asking for the same picture share one download.
    public func image(_ url: URL, maxPixelSize: Int? = nil, animated: Bool = false) async throws -> LoadedImage {
        let key = Self.key(url, maxPixelSize, animated)
        if let done = memory.object(forKey: key as NSString) { return done }
        let task: Task<LoadedImage, any Error> = lock.withLock {
            if let task = running[key] { return task }
            let task = Task { [session] in
                let data = try await Self.download(url, with: session)
                let image = animated
                    ? Self.decodeFrames(data, maxPixelSize: maxPixelSize)
                    : Self.decode(data, maxPixelSize: maxPixelSize)
                guard let image else { throw Failure.notAPicture }
                return image
            }
            running[key] = task
            return task
        }
        defer { lock.withLock { running[key] = nil } }
        let image = try await task.value
        memory.setObject(image, forKey: key as NSString, cost: image.cost)
        return image
    }

    /// The picture's own bytes, unchanged, for saving it. Fetched the same way shown
    /// pictures are, so it uses the app's network setting too.
    public func originalData(_ url: URL) async throws -> Data {
        try await Self.download(url, with: session)
    }

    /// Where downloaded pictures are kept.
    public static var folder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appending(path: "OpenLemmyImages", directoryHint: .isDirectory)
    }

    /// Forgets every downloaded and decoded picture.
    public func removeAll() {
        memory.removeAllObjects()
        session.configuration.urlCache?.removeAllCachedResponses()
    }

    private static func key(_ url: URL, _ size: Int?, _ animated: Bool) -> String {
        "\(animated ? "a" : "s")\(size ?? 0)|\(url.absoluteString)"
    }

    private static func download(_ url: URL, with session: URLSession) async throws -> Data {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http", url.host() != nil,
              !LocalAddress.isLocal(url) else {
            throw Failure.unsupportedAddress
        }
        let (data, response) = try await session.data(from: url, delegate: MediaRedirectGuard.shared)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw Failure.http(http.statusCode)
        }
        guard data.count <= maxBytes else { throw Failure.tooLarge }
        return data
    }

    /// Decodes straight to the shown size, which keeps memory low for large photos.
    static func decode(_ data: Data, maxPixelSize: Int?) -> LoadedImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              CGImageSourceGetCount(source) > 0 else { return nil }
        var thumbnail: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        if let maxPixelSize, maxPixelSize > 0 {
            thumbnail[kCGImageSourceThumbnailMaxPixelSize] = maxPixelSize
        } else if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int {
            // Full size, but never beyond what any screen needs.
            thumbnail[kCGImageSourceThumbnailMaxPixelSize] = min(max(width, height), 4096)
        }
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnail as CFDictionary) else { return nil }
        return LoadedImage(image)
    }

    /// Decoded frames of one moving picture may take this much memory; larger ones are
    /// decoded smaller, and still too large ones keep only their first frame.
    static let animationBudget = 48 * 1024 * 1024
    static let maxFrames = 500

    /// All frames of a GIF, APNG or animated WebP; a still picture as `decode` gives it.
    static func decodeFrames(_ data: Data, maxPixelSize: Int?) -> LoadedImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 1, count <= maxFrames,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0 else {
            return decode(data, maxPixelSize: maxPixelSize)
        }
        var side = min(max(width, height), maxPixelSize ?? 4096)
        // Shrink until every frame fits the budget, but not into a smudge.
        let perPixel = 4 * count
        let longToShort = Double(max(width, height)) / Double(min(width, height))
        while side > 64, Double(side * side) / longToShort * Double(perPixel) > Double(animationBudget) {
            side = side * 3 / 4
        }
        guard Double(side * side) / longToShort * Double(perPixel) <= Double(animationBudget) else {
            return decode(data, maxPixelSize: maxPixelSize)
        }
        let thumbnail: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        var frames: [CGImage] = []
        var delays: [Double] = []
        for index in 0..<count {
            guard let frame = CGImageSourceCreateThumbnailAtIndex(source, index, thumbnail as CFDictionary) else { continue }
            frames.append(frame)
            delays.append(delay(of: source, at: index))
        }
        guard frames.count > 1 else { return frames.first.map(LoadedImage.init) }
        return LoadedImage(frames: frames, delays: delays)
    }

    /// How long a frame shows. Like browsers, delays of 10 ms or less count as 0.1 s.
    static func delay(of source: CGImageSource, at index: Int) -> Double {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
        let containers: [(CFString, CFString, CFString)] = [
            (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime),
            (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime, kCGImagePropertyAPNGDelayTime),
            (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPUnclampedDelayTime, kCGImagePropertyWebPDelayTime),
        ]
        for (container, unclamped, clamped) in containers {
            guard let values = properties[container] as? [CFString: Any] else { continue }
            let value = (values[unclamped] as? Double) ?? (values[clamped] as? Double) ?? 0
            return value < 0.011 ? 0.1 : value
        }
        return 0.1
    }
}

extension NetworkConfiguration {
    /// Like `makeSession`, with a disk cache of its own and no cookies.
    public func makeImageSession() -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = timeout
        config.httpAdditionalHeaders = ["User-Agent": Self.userAgent]
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        // Picture addresses don't change what they show, so a kept copy is good enough.
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.urlCache = URLCache(memoryCapacity: 0, diskCapacity: 300 * 1024 * 1024, directory: ImagePipeline.folder)
        applyProxy(to: config)
        return URLSession(configuration: config)
    }
}
