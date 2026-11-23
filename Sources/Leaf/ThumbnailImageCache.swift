import AppKit
import ImageIO

/// Decode only enough pixels for the small artwork cards. NSCache can evict
/// thumbnails under memory pressure; original/user-uploaded files stay intact.
@MainActor
enum ThumbnailImageCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 32
        cache.totalCostLimit = 4 * 1024 * 1024
        return cache
    }()

    static func image(at url: URL, maxPixels: Int = 192) -> NSImage? {
        guard maxPixels > 0,
              let attributes = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else { return nil }
        let key = "\(url.path)|\(attributes.contentModificationDate?.timeIntervalSince1970 ?? 0)|\(attributes.fileSize ?? 0)|\(maxPixels)" as NSString
        if let image = cache.object(forKey: key) { return image }
        return autoreleasepool {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true
                  ] as CFDictionary) else { return nil }
            let image = NSImage(cgImage: thumbnail, size: NSSize(width: thumbnail.width / 2, height: thumbnail.height / 2))
            cache.setObject(image, forKey: key, cost: thumbnail.bytesPerRow * thumbnail.height)
            return image
        }
    }
}
