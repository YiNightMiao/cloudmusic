import Foundation
import CoreImage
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
    private let backdrops: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 64
        return cache
    }()
    private lazy var imageContext = CIContext(options: [.cacheIntermediates: false])

    func playerBackdrop(url: URL?, asset: String?) async -> UIImage? {
        let key: NSString
        if let asset { key = "asset:\(asset)" as NSString }
        else if let url { key = url.absoluteString as NSString }
        else { return nil }
        if let cached = backdrops.object(forKey: key) { return cached }

        let image: UIImage?
        if let asset { image = UIImage(named: asset) }
        else if let url { image = await self.image(for: url, pixelSize: 512) }
        else { return nil }
        if let cached = backdrops.object(forKey: key) { return cached }
        guard let bitmap = image?.cgImage, !Task.isCancelled else { return nil }
        let source = CIImage(cgImage: bitmap)
        let scale = 64 / max(source.extent.width, source.extent.height)
        let thumbnail = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let blurred = thumbnail.clampedToExtent()
            .applyingGaussianBlur(sigma: 7)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.18])
        guard let rendered = imageContext.createCGImage(blurred, from: thumbnail.extent.integral) else { return nil }
        let result = UIImage(cgImage: rendered)
        backdrops.setObject(result, forKey: key)
        return result
    }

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
