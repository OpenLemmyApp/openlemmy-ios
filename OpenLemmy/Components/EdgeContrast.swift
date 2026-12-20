import SwiftUI
import UIKit
import OpenLemmyKit

/// Decides whether a profile picture needs a thin ring to stand out from what is behind it:
/// the bottom-left of the banner and the page. Worked out once per picture, banner and theme.
enum EdgeContrast {
    /// Colours closer than this (straight-line distance in RGB, 0…1.73) count as the same.
    static let threshold: CGFloat = 0.22

    /// The ring colour, or nil when the picture already stands out.
    @MainActor
    static func ring(avatar: URL, banner: URL?, page: UIColor) async -> Color? {
        let key = "\(avatar.absoluteString)|\(banner?.absoluteString ?? "-")|\(page.description)" as NSString
        if let known = cache.object(forKey: key) { return known.color }

        guard let picture = try? await ImagePipeline.shared.image(avatar, maxPixelSize: 64).cgImage,
              let edge = average(picture, page: page, keep: isOnRim) else { return nil }
        var behind = [rgb(page)]
        if let banner, let wide = try? await ImagePipeline.shared.image(banner, maxPixelSize: 200).cgImage,
           let corner = average(wide, page: page, keep: { x, y in x < 0.3 && y > 0.7 }) {
            behind.append(corner)
        }
        let clashes = behind.contains { distance($0, edge) < threshold }
        let ring: Color? = clashes ? (luminance(edge) > 0.5 ? Color.black : Color.white).opacity(0.55) : nil
        cache.setObject(Answer(color: ring), forKey: key)
        return ring
    }

    private final class Answer {
        let color: Color?
        init(color: Color?) { self.color = color }
    }

    @MainActor private static let cache = NSCache<NSString, Answer>()

    private typealias RGB = (r: CGFloat, g: CGFloat, b: CGFloat)

    /// The outer band of the circle the picture is cut to.
    private static func isOnRim(_ x: CGFloat, _ y: CGFloat) -> Bool {
        let d = hypot(x - 0.5, y - 0.5)
        return d > 0.4 && d <= 0.5
    }

    /// The mean colour of the pixels `keep` picks (x and y from 0 to 1, top left first),
    /// with see-through parts laid over the page colour.
    private static func average(_ image: CGImage, page: UIColor, keep: (CGFloat, CGFloat) -> Bool) -> RGB? {
        let side = 32
        let bytes = side * 4
        var pixels = [UInt8](repeating: 0, count: side * bytes)
        guard let context = CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: bytes,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: side, height: side)
        context.setFillColor(page.cgColor)
        context.fill(rect)
        context.draw(image, in: rect)

        var sum: RGB = (0, 0, 0)
        var count: CGFloat = 0
        for row in 0..<side {
            for column in 0..<side {
                // Bitmap rows run from the top here.
                let x = (CGFloat(column) + 0.5) / CGFloat(side)
                let y = (CGFloat(row) + 0.5) / CGFloat(side)
                guard keep(x, y) else { continue }
                let i = row * bytes + column * 4
                sum.r += CGFloat(pixels[i]) / 255
                sum.g += CGFloat(pixels[i + 1]) / 255
                sum.b += CGFloat(pixels[i + 2]) / 255
                count += 1
            }
        }
        guard count > 0 else { return nil }
        return (sum.r / count, sum.g / count, sum.b / count)
    }

    private static func rgb(_ color: UIColor) -> RGB {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r, g, b)
    }

    private static func distance(_ a: RGB, _ b: RGB) -> CGFloat {
        sqrt(pow(a.r - b.r, 2) + pow(a.g - b.g, 2) + pow(a.b - b.b, 2))
    }

    private static func luminance(_ c: RGB) -> CGFloat {
        0.299 * c.r + 0.587 * c.g + 0.114 * c.b
    }
}
