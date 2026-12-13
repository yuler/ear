import Foundation
import ImageIO
import UIKit

/// In-memory cache + off-main-thread downsampled decoder for local video/audio thumbnails.
/// Avoids main-thread `Data(contentsOf:)` / full-resolution `UIImage` decoding while scrolling
/// Home or rendering the mini-player.
final class ThumbnailImageCache: @unchecked Sendable {
    static let shared = ThumbnailImageCache()

    private let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 120
        c.totalCostLimit = 48 * 1024 * 1024
        return c
    }()

    private let pathCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 120
        c.totalCostLimit = 48 * 1024 * 1024
        return c
    }()

    func cachedImage(for url: URL, maxPixelSize: CGFloat) -> UIImage? {
        cache.object(forKey: cacheKey(for: url, maxPixelSize: maxPixelSize))
    }

    /// Returns any previously decoded image for this file path (e.g. from a Home poster card)
    /// so transitions can display a poster synchronously on frame 0 without waiting for a new decode.
    func cachedImage(for url: URL) -> UIImage? {
        pathCache.object(forKey: url.path as NSString)
    }

    func loadImage(from url: URL, maxPixelSize: CGFloat = 640) async -> UIImage? {
        let key = cacheKey(for: url, maxPixelSize: maxPixelSize)
        if let hit = cache.object(forKey: key) {
            return hit
        }

        let decoded: UIImage? = await Task.detached(priority: .userInitiated) {
            Self.decodeDownsampled(url: url, maxPixelSize: maxPixelSize)
        }.value

        if let decoded {
            let cost = Int(decoded.size.width * decoded.size.height * decoded.scale * decoded.scale * 4)
            let safeCost = max(1, cost)
            cache.setObject(decoded, forKey: key, cost: safeCost)
            pathCache.setObject(decoded, forKey: url.path as NSString, cost: safeCost)
        }
        return decoded
    }

    private func cacheKey(for url: URL, maxPixelSize: CGFloat) -> NSString {
        "\(url.path)#\(Int(maxPixelSize.rounded()))" as NSString
    }

    private static func decodeDownsampled(url: URL, maxPixelSize: CGFloat) -> UIImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, Int(maxPixelSize.rounded())),
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}
