import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Gets a picked photo ready for upload.
///
/// Photos from a phone carry metadata: GPS position, camera serial numbers, capture time.
/// Posting that to a public, federated server would be a privacy leak, so the image is
/// redrawn from its pixels and written out fresh. Nothing from the original metadata is
/// copied across. Large photos are scaled down so uploads stay fast.
public enum ImagePreparation {
    public struct Prepared: Sendable, Equatable {
        public let data: Data
        public let mimeType: String
        public let filename: String
    }

    public enum Failure: Error, Equatable {
        case unreadable
    }

    /// Longest side after scaling. Lemmy's default upload limit is a few megabytes.
    public static let maxPixelSize = 2560

    public static func prepare(_ original: Data, maxPixelSize: Int = maxPixelSize) throws -> Prepared {
        guard let source = CGImageSourceCreateWithData(original as CFData, nil),
              CGImageSourceGetCount(source) > 0 else { throw Failure.unreadable }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            // Applies the EXIF orientation to the pixels, since the tag itself is dropped.
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw Failure.unreadable
        }

        // Keep transparency as PNG; everything else becomes JPEG.
        let hasAlpha: Bool = switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
        let type: UTType = hasAlpha ? .png : .jpeg

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output, type.identifier as CFString, 1, nil
        ) else { throw Failure.unreadable }
        var properties: [CFString: Any] = [:]
        if !hasAlpha { properties[kCGImageDestinationLossyCompressionQuality] = 0.85 }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure.unreadable }

        let ext = hasAlpha ? "png" : "jpg"
        return Prepared(
            data: output as Data,
            mimeType: hasAlpha ? "image/png" : "image/jpeg",
            filename: "image.\(ext)"
        )
    }
}
