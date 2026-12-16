#if os(WASI)
@_exported import CoreGraphics
import Foundation

// WASI Foundation does not bridge these value types to Core Foundation objects.
public typealias CFData = Data
public typealias CFString = String
public typealias CFDictionary = [String: Any]

public let kCGImageSourceShouldCache = "kCGImageSourceShouldCache"
public let kCGImageSourceShouldCacheImmediately = "kCGImageSourceShouldCacheImmediately"
public let kCGImageSourceCreateThumbnailFromImageAlways = "kCGImageSourceCreateThumbnailFromImageAlways"
public let kCGImageSourceCreateThumbnailFromImageIfAbsent = "kCGImageSourceCreateThumbnailFromImageIfAbsent"
public let kCGImageSourceCreateThumbnailWithTransform = "kCGImageSourceCreateThumbnailWithTransform"
public let kCGImageSourceThumbnailMaxPixelSize = "kCGImageSourceThumbnailMaxPixelSize"

public final class CGImageSource: Sendable {
    fileprivate let data: Data

    fileprivate init(data: Data) {
        self.data = data
    }
}

public func CGImageSourceCreateWithData(_ data: CFData, _ options: CFDictionary?) -> CGImageSource? {
    guard CGImage.canDecode(data) else { return nil }
    return CGImageSource(data: data)
}

public func CGImageSourceGetCount(_ source: CGImageSource) -> Int { 1 }

public func CGImageSourceCreateImageAtIndex(
    _ source: CGImageSource, _ index: Int, _ options: CFDictionary?
) -> CGImage? {
    guard index == 0 else { return nil }
    return CGImage.decode(source.data)
}

public func CGImageSourceCreateThumbnailAtIndex(
    _ source: CGImageSource, _ index: Int, _ options: CFDictionary?
) -> CGImage? {
    guard index == 0,
          options?[kCGImageSourceCreateThumbnailFromImageAlways] as? Bool == true
              || options?[kCGImageSourceCreateThumbnailFromImageIfAbsent] as? Bool == true else { return nil }

    var maximum: UInt32 = 0
    if let size = options?[kCGImageSourceThumbnailMaxPixelSize] {
        let number: Double
        switch size {
        case let value as CGFloat: number = Double(value)
        case let value as Double: number = value
        case let value as Int: number = Double(value)
        case let value as NSNumber: number = value.doubleValue
        default: return nil
        }
        guard number.isFinite, number >= 1 else { return nil }
        maximum = UInt32(min(number, Double(UInt32.max)).rounded(.down))
    }
    return CGImage.decode(source.data, maximum: maximum,
                          transform: options?[kCGImageSourceCreateThumbnailWithTransform] as? Bool == true)
}
#endif
