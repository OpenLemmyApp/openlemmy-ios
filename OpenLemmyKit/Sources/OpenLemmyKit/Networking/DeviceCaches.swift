import Foundation

/// The pictures and videos the app keeps on the device so they don't download again.
public enum DeviceCaches {
    /// The app's own folders, and the system's shared web cache (anything that ever used
    /// `URLCache.shared` leaves responses there).
    static var folders: [URL] {
        var all = [ImagePipeline.folder, VideoStore.folder]
        if let id = Bundle.main.bundleIdentifier {
            all.append(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                .appending(path: id, directoryHint: .isDirectory).appending(path: "fsCachedData"))
        }
        return all
    }

    /// Bytes kept, in all.
    public static func size() -> Int64 {
        folders.reduce(0) { $0 + bytes(in: $1) }
    }

    /// Deletes every kept picture and video. What is on screen stays until it is drawn again.
    public static func removeAll() {
        ImagePipeline.shared.removeAll()
        URLCache.shared.removeAllCachedResponses()
        let files = FileManager.default
        if let videos = try? files.contentsOfDirectory(at: VideoStore.folder, includingPropertiesForKeys: nil) {
            for video in videos { try? files.removeItem(at: video) }
        }
    }

    private static func bytes(in folder: URL) -> Int64 {
        guard let walker = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey]
        ) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in walker {
            let values = try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey])
            if values?.isRegularFile == true { total += Int64(values?.totalFileAllocatedSize ?? 0) }
        }
        return total
    }
}
