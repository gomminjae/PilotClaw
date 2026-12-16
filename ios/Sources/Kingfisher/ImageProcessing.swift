#if os(WASI)
import Foundation
import ImageIO
import UIKit
import Synchronization

public typealias KFCrossPlatformImage = UIImage

public enum ImageProcessItem: Sendable {
    case image(KFCrossPlatformImage)
    case data(Data)
}

public protocol ImageProcessor: Sendable {
    var identifier: String { get }
    func process(item: ImageProcessItem, options: KingfisherParsedOptionsInfo) -> KFCrossPlatformImage?
}

public enum KingfisherOptionsInfoItem: Sendable {
    case processor(any ImageProcessor)
    case scaleFactor(CGFloat)
}

public typealias KingfisherOptionsInfo = [KingfisherOptionsInfoItem]

public struct KingfisherParsedOptionsInfo: Sendable {
    public var processor: any ImageProcessor = DefaultImageProcessor.default
    public var scaleFactor: CGFloat = 1

    public init(_ options: KingfisherOptionsInfo? = nil) {
        for option in options ?? [] {
            switch option {
            case .processor(let processor): self.processor = processor
            case .scaleFactor(let scale): scaleFactor = scale.isFinite && scale > 0 ? scale : 1
            }
        }
    }
}

public struct DefaultImageProcessor: ImageProcessor {
    public static let `default` = DefaultImageProcessor()
    public let identifier = ""

    public init() {}

    public func process(item: ImageProcessItem, options: KingfisherParsedOptionsInfo) -> KFCrossPlatformImage? {
        switch item {
        case .data(let data):
            return UIImage(data: data, scale: options.scaleFactor)
        case .image(let image):
            guard let bitmap = image.cgImage, image.scale != options.scaleFactor else { return image }
            return UIImage(cgImage: bitmap, scale: options.scaleFactor, orientation: image.imageOrientation)
        }
    }
}

public struct DownsamplingImageProcessor: ImageProcessor {
    public let size: CGSize
    public let identifier: String

    public init(size: CGSize) {
        self.size = size
        identifier = "com.onevcat.Kingfisher.DownsamplingImageProcessor(\(size))"
    }

    public func process(item: ImageProcessItem, options: KingfisherParsedOptionsInfo) -> KFCrossPlatformImage? {
        let data: Data?
        switch item {
        case .data(let bytes): data = bytes
        case .image(let image): data = image.pngData()
        }
        let limit = max(size.width, size.height) * options.scaleFactor
        guard limit.isFinite, limit >= 1, let data,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: limit
              ] as CFDictionary) else { return nil }
        return UIImage(cgImage: thumbnail, scale: options.scaleFactor, orientation: .up)
    }
}

public final class ImageCache: Sendable {
    public static let `default` = ImageCache()

    private let images = Mutex(NSCache<NSString, UIImage>())

    private init() {
        images.withLock { $0.totalCostLimit = 48 * 1024 * 1024 }
    }

    public func retrieveImageInMemoryCache(forKey key: String, options: KingfisherOptionsInfo) -> KFCrossPlatformImage? {
        image(for: key, options: KingfisherParsedOptionsInfo(options))
    }

    func image(for key: String, options: KingfisherParsedOptionsInfo) -> UIImage? {
        images.withLock { $0.object(forKey: cacheKey(key, options: options)) }
    }

    func store(_ image: UIImage, for key: String, options: KingfisherParsedOptionsInfo) {
        guard let bitmap = image.cgImage else { return }
        let cost = bitmap.bytesPerRow * bitmap.height
        images.withLock { $0.setObject(image, forKey: cacheKey(key, options: options), cost: cost) }
    }

    private func cacheKey(_ key: String, options: KingfisherParsedOptionsInfo) -> NSString {
        "\(key.utf8.count):\(key)\(options.processor.identifier)@\(options.scaleFactor)" as NSString
    }
}
#endif
