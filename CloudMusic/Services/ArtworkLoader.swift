import Foundation
import ImageIO
import UIKit

actor ArtworkLoader {
    static let shared = ArtworkLoader()

    private struct Key: Hashable {
        let url: URL
        let pixelSize: Int
        var cacheKey: NSString { "\(pixelSize):\(url.absoluteString)" as NSString }
    }

    private let images: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()
    nonisolated func cachedImage(for url: URL, pixelSize: Int) -> UIImage? {
        images.object(forKey: Key(url: url, pixelSize: pixelSize).cacheKey)
    }

    private var requests: [Key: Task<UIImage?, Never>] = [:]

    func image(for url: URL, pixelSize: Int) async -> UIImage? {
        let key = Key(url: url, pixelSize: pixelSize)
        if let image = images.object(forKey: key.cacheKey) { return image }
        if let request = requests[key] { return await request.value }

        let request = Task.detached(priority: .utility) { () -> UIImage? in
            guard let (data, response) = try? await URLSession.shared.data(from: url),
                  let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode),
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceThumbnailMaxPixelSize: pixelSize
                  ] as CFDictionary) else { return nil }
            return UIImage(cgImage: image)
        }
        requests[key] = request
        let image = await request.value
        requests[key] = nil
        if let image, let bitmap = image.cgImage {
            images.setObject(image, forKey: key.cacheKey, cost: bitmap.bytesPerRow * bitmap.height)
        }
        return image
    }
}
