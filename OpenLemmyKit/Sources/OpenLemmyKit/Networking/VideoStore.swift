import CryptoKit
import Foundation

/// Fetches videos for playing inside the app.
///
/// The player itself would make its own requests, around the app's network setting (and a
/// proxy such as Tor). So the file is downloaded through the same kind of session as pictures,
/// kept in the caches folder, and the player only ever gets that local file.
public final class VideoStore: @unchecked Sendable {
    public enum Failure: Error, Equatable {
        case tooLarge
        case http(Int)
        case notAVideo
        case unsupportedAddress
    }

    nonisolated(unsafe) public private(set) static var shared = VideoStore(network: .direct)

    public static func configure(_ network: NetworkConfiguration) {
        shared.invalidate()
        shared = VideoStore(network: network)
    }

    /// Larger videos are opened in the browser instead.
    public static let maxBytes: Int64 = 200 * 1024 * 1024
    /// Kept videos are trimmed, oldest first, to this size.
    static let keptBytes: Int64 = 500 * 1024 * 1024

    /// What AVFoundation plays. WebM is not among them on iOS.
    private static let playable: Set<String> = ["mp4", "m4v", "mov"]

    private let session: URLSession
    private let folder: URL
    private let limit: Int64
    private let lock = NSLock()
    private var running: [URL: Task<URL, any Error>] = [:]

    public convenience init(network: NetworkConfiguration) {
        self.init(session: network.makeImageSession(), folder: Self.folder)
    }

    /// Where downloaded videos are kept.
    public static var folder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appending(path: "OpenLemmyVideos", directoryHint: .isDirectory)
    }

    /// Cancels downloads in flight; used when the app switches network.
    public func invalidate() {
        session.invalidateAndCancel()
    }

    init(session: URLSession, folder: URL, limit: Int64 = maxBytes) {
        self.session = session
        self.folder = folder
        self.limit = limit
    }

    /// Whether the app can play this video itself; otherwise it is offered as a link.
    public static func canPlay(_ url: URL, contentType: String? = nil) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return false }
        let type = contentType?.lowercased() ?? ""
        if type.contains("webm") { return false }
        let ext = url.pathExtension.lowercased()
        return playable.contains(ext) || (ext.isEmpty && type.hasPrefix("video/"))
    }

    /// The video, already downloaded.
    public func kept(_ url: URL) -> URL? {
        let file = place(for: url)
        return FileManager.default.fileExists(atPath: file.path()) ? file : nil
    }

    /// Downloads the video, or hands back the kept copy. `progress` gets 0...1 as it arrives.
    public func file(for url: URL, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> URL {
        if let kept = kept(url) { return kept }
        let task: Task<URL, any Error> = lock.withLock {
            if let task = running[url] { return task }
            let task = Task { [self] in try await download(url, progress: progress) }
            running[url] = task
            return task
        }
        defer { lock.withLock { running[url] = nil } }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// Forgets every kept video.
    public func removeAll() {
        try? FileManager.default.removeItem(at: folder)
    }

    private func place(for url: URL) -> URL {
        let name = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        let ext = url.pathExtension.lowercased()
        return folder.appending(path: "\(name).\(Self.playable.contains(ext) ? ext : "mp4")")
    }

    private func download(_ url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http", url.host() != nil,
              !LocalAddress.isLocal(url) else {
            throw Failure.unsupportedAddress
        }
        let watcher = DownloadWatcher(limit: limit, progress: progress)
        let (temporary, response): (URL, URLResponse)
        do {
            (temporary, response) = try await session.download(from: url, delegate: watcher)
        } catch {
            if watcher.overLimit { throw Failure.tooLarge }
            throw error
        }
        defer { try? FileManager.default.removeItem(at: temporary) }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw Failure.http(http.statusCode)
        }
        let type = response.mimeType?.lowercased() ?? ""
        if type.hasPrefix("text/") || type.hasPrefix("image/") || type.contains("json") { throw Failure.notAVideo }
        let size = (try? FileManager.default.attributesOfItem(atPath: temporary.path())[.size] as? Int64) ?? 0
        guard size <= limit else { throw Failure.tooLarge }

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = place(for: url)
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: temporary, to: file)
        trim(keeping: file)
        progress(1)
        return file
    }

    /// Removes the oldest kept videos until the folder is small enough again.
    private func trim(keeping newest: URL) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)) else { return }
        let sized = files.compactMap { file -> (URL, Date, Int64)? in
            guard let values = try? file.resourceValues(forKeys: keys) else { return nil }
            return (file, values.contentModificationDate ?? .distantPast, Int64(values.fileSize ?? 0))
        }.sorted { $0.1 < $1.1 }
        var total = sized.reduce(0) { $0 + $1.2 }
        for (file, _, size) in sized where total > Self.keptBytes && file != newest {
            try? FileManager.default.removeItem(at: file)
            total -= size
        }
    }
}

/// Reports progress and stops a download that grows past the limit.
private final class DownloadWatcher: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let limit: Int64
    let progress: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var stopped = false

    var overLimit: Bool { lock.withLock { stopped } }

    init(limit: Int64, progress: @escaping @Sendable (Double) -> Void) {
        self.limit = limit
        self.progress = progress
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > limit || totalBytesExpectedToWrite > limit {
            lock.withLock { stopped = true }
            downloadTask.cancel()
            return
        }
        if totalBytesExpectedToWrite > 0 {
            progress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
        }
    }

    /// Like the picture downloads: never on to an address on the phone or the home network.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        guard let url = request.url, !LocalAddress.isLocal(url) else { return nil }
        return request
    }

    // The async `download(from:delegate:)` call hands over the file itself.
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}
