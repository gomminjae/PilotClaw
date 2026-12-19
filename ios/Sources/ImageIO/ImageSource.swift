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

public let kCGImagePropertyGIFDictionary = "{GIF}"
public let kCGImagePropertyGIFDelayTime = "DelayTime"
public let kCGImagePropertyGIFUnclampedDelayTime = "UnclampedDelayTime"
public let kCGImagePropertyGIFLoopCount = "LoopCount"
public let kCGImagePropertyGIFCanvasPixelWidth = "CanvasPixelWidth"
public let kCGImagePropertyGIFCanvasPixelHeight = "CanvasPixelHeight"
public let kCGImagePropertyPixelWidth = "PixelWidth"
public let kCGImagePropertyPixelHeight = "PixelHeight"

public final class CGImageSource: Sendable {
    fileprivate enum Contents: Sendable {
        case still(Data)
        case gif(CGImage.GIF)
    }

    fileprivate let contents: Contents

    fileprivate init(_ contents: Contents) {
        self.contents = contents
    }
}

public func CGImageSourceCreateWithData(_ data: CFData, _ options: CFDictionary?) -> CGImageSource? {
    if data.starts(with: "GIF87a".utf8) || data.starts(with: "GIF89a".utf8) {
        return CGImage.decodeGIF(data).map { CGImageSource(.gif($0)) }
    }
    guard CGImage.canDecode(data) else { return nil }
    return CGImageSource(.still(data))
}

public func CGImageSourceGetCount(_ source: CGImageSource) -> Int {
    switch source.contents {
    case .still: 1
    case let .gif(gif): gif.frames.count
    }
}

public func CGImageSourceCopyProperties(_ source: CGImageSource, _ options: CFDictionary?) -> CFDictionary? {
    guard case let .gif(gif) = source.contents, let first = gif.frames.first else { return nil }
    var properties = [kCGImagePropertyGIFCanvasPixelWidth: first.image.width,
                      kCGImagePropertyGIFCanvasPixelHeight: first.image.height]
    properties[kCGImagePropertyGIFLoopCount] = gif.loopCount
    return [kCGImagePropertyGIFDictionary: properties]
}

public func CGImageSourceCopyPropertiesAtIndex(
    _ source: CGImageSource, _ index: Int, _ options: CFDictionary?
) -> CFDictionary? {
    guard case let .gif(gif) = source.contents, gif.frames.indices.contains(index) else { return nil }
    let (image, delay) = gif.frames[index]
    var properties: CFDictionary = [
        kCGImagePropertyPixelWidth: image.width,
        kCGImagePropertyPixelHeight: image.height
    ]
    if let delay {
        properties[kCGImagePropertyGIFDictionary] = [
            kCGImagePropertyGIFDelayTime: delay < 0.02 ? 0.1 : delay,
            kCGImagePropertyGIFUnclampedDelayTime: delay
        ]
    }
    return properties
}

public func CGImageSourceCreateImageAtIndex(
    _ source: CGImageSource, _ index: Int, _ options: CFDictionary?
) -> CGImage? {
    switch source.contents {
    case let .still(data): index == 0 ? CGImage.decode(data) : nil
    case let .gif(gif): gif.frames.indices.contains(index) ? gif.frames[index].image : nil
    }
}

public func CGImageSourceCreateThumbnailAtIndex(
    _ source: CGImageSource, _ index: Int, _ options: CFDictionary?
) -> CGImage? {
    guard (0..<CGImageSourceGetCount(source)).contains(index),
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
    switch source.contents {
    case let .still(data):
        return CGImage.decode(data, maximum: maximum,
                              transform: options?[kCGImageSourceCreateThumbnailWithTransform] as? Bool == true)
    case let .gif(gif):
        return gif.frames[index].image.thumbnail(maximum: maximum)
    }
}
#endif
