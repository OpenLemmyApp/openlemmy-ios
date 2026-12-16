import Foundation

/// An image the signed-in user has on their instance, whether or not anything still shows it.
public struct Upload: Identifiable, Sendable, Hashable {
    /// What `deleteImage` needs.
    public let image: UploadedImage
    public let date: Date
    /// A small version made by the instance.
    public let thumbnailURL: URL
    /// Lemmy 1.0 also lists the previews it made itself for the links you posted.
    /// This is the title of that post.
    public let previewOfPost: String?

    public var id: String { image.filename }

    public init(image: UploadedImage, date: Date, thumbnailURL: URL, previewOfPost: String? = nil) {
        self.image = image
        self.date = date
        self.thumbnailURL = thumbnailURL
        self.previewOfPost = previewOfPost
    }

    /// True when `url` shows this file, on the same instance.
    public func isShown(by url: URL?) -> Bool {
        guard let url else { return false }
        return url.host()?.lowercased() == image.url.host()?.lowercased() && url.lastPathComponent == image.filename
    }
}

/// Every upload, or the part of them that was asked for.
public struct UploadList: Sendable, Hashable {
    public var uploads: [Upload]
    /// False when the instance has more than this.
    public var isComplete: Bool
}

extension LemmyClient {
    /// All uploads, newest first. They are read in one go because deleting shifts the pages of
    /// Lemmy 0.19 and breaks the cursor of 1.0, and because 1.0 does not sort them by date.
    public func allUploads(maxPages: Int = 40) async throws -> UploadList {
        var found: [String: Upload] = [:]
        var cursor: String?
        for _ in 0..<maxPages {
            let page = try await uploads(cursor: cursor)
            for upload in page.items { found[upload.id] = upload }
            guard let next = page.nextCursor, next != cursor else {
                return UploadList(uploads: Self.newestFirst(found.values), isComplete: true)
            }
            cursor = next
        }
        return UploadList(uploads: Self.newestFirst(found.values), isComplete: false)
    }

    private static func newestFirst(_ uploads: some Sequence<Upload>) -> [Upload] {
        uploads.sorted { ($0.date, $0.id) > ($1.date, $1.id) }
    }
}
