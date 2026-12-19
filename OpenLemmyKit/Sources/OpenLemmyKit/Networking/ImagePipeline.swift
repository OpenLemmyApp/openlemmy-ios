import Foundation
import ImageIO

/// A decoded picture. `CGImage` is immutable, so it is safe to hand between threads.
public final class LoadedImage: @unchecked Sendable {
    public let cgImage: CGImage
    public var pixelSize: CGSize { CGSize(width: cgImage.width, height: cgImage.height) }

    init(_ cgImage: CGImage) { self.cgImage = cgImage }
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

    init(session: URLSession) {
        self.session = session
        memory.totalCostLimit = 150 * 1024 * 1024
    }

    /// Already decoded at this size, without waiting.
    public func cached(_ url: URL, maxPixelSize: Int? = nil) -> LoadedImage? {
        memory.object(forKey: Self.key(url, maxPixelSize) as NSString)
    }

    /// The picture at `url`, shrunk so its longer side is at most `maxPixelSize` pixels.
    /// Several views asking for the same picture share one download.
    public func image(_ url: URL, maxPixelSize: Int? = nil) async throws -> LoadedImage {
        let key = Self.key(url, maxPixelSize)
        if let done = memory.object(forKey: key as NSString) { return done }
        let task: Task<LoadedImage, any Error> = lock.withLock {
            if let task = running[key] { return task }
            let task = Task { [session] in
                let data = try await Self.download(url, with: session)
                guard let image = Self.decode(data, maxPixelSize: maxPixelSize) else { throw Failure.notAPicture }
                return image
            }
            running[key] = task
            return task
        }
        defer { lock.withLock { running[key] = nil } }
        let image = try await task.value
        memory.setObject(image, forKey: key as NSString, cost: image.cgImage.bytesPerRow * image.cgImage.height)
        return image
    }

    /// Forgets every downloaded and decoded picture.
    public func removeAll() {
        memory.removeAllObjects()
        session.configuration.urlCache?.removeAllCachedResponses()
    }

    private static func key(_ url: URL, _ size: Int?) -> String {
        "\(size ?? 0)|\(url.absoluteString)"
    }

    private static func download(_ url: URL, with session: URLSession) async throws -> Data {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http", url.host() != nil else {
            throw Failure.unsupportedAddress
        }
        let (data, response) = try await session.data(from: url)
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
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appending(path: "OpenLemmyImages", directoryHint: .isDirectory)
        config.urlCache = URLCache(memoryCapacity: 0, diskCapacity: 300 * 1024 * 1024, directory: folder)
        applyProxy(to: config)
        return URLSession(configuration: config)
    }
}
