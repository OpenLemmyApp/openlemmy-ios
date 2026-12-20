import Foundation
import Photos
import ImageIO
import UniformTypeIdentifiers
import UIKit
import OpenLemmyKit

/// Saves a post's picture or video to the Photos library. Asks only to add, never to read.
enum MediaSaver {
    enum Failure: LocalizedError {
        case notAllowed
        case notAPicture

        var errorDescription: String? {
            switch self {
            case .notAllowed:
                String(localized: "OpenLemmy may not add to Photos. You can allow it in the Settings app.")
            case .notAPicture:
                String(localized: "This picture can't be saved.")
            }
        }
    }

    /// Kinds Photos keeps as they are; anything else (WebP, AVIF) is saved as JPEG.
    private static let keptTypes: Set<String> = [
        UTType.jpeg.identifier, UTType.png.identifier, UTType.gif.identifier, UTType.heic.identifier,
    ]

    static func saveImage(from url: URL) async throws {
        try await allow()
        let data = try await ImagePipeline.shared.originalData(url)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) as String? else { throw Failure.notAPicture }
        let saved: Data
        if keptTypes.contains(type) {
            saved = data
        } else {
            guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.92) else { throw Failure.notAPicture }
            saved = jpeg
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: saved, options: nil)
        }
    }

    /// The video is downloaded the way playing it does (or taken from there if it already was).
    static func saveVideo(from url: URL) async throws {
        try await allow()
        let file = try await VideoStore.shared.file(for: url)
        guard file.isFileURL else { throw Failure.notAPicture }
        try await PHPhotoLibrary.shared().performChanges {
            _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: file)
        }
    }

    private static func allow() async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw Failure.notAllowed }
    }
}
