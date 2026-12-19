#if os(WASI)
@_exported import Foundation
import PilotClawLayoutABI

public final class CGImage: Sendable {
    public let width: Int
    public let height: Int
    public var bitsPerComponent: Int { 8 }
    public var bitsPerPixel: Int { 32 }
    public var bytesPerRow: Int { width * 4 }

    private let rgba: Data
    package let sourceOrientation: UInt8

    private init(width: Int, height: Int, rgba: Data, orientation: UInt8) {
        self.width = width
        self.height = height
        self.rgba = rgba
        self.sourceOrientation = orientation
    }

    private convenience init?(_ raster: PilotClawRasterBuffer) {
        guard let bytes = raster.data else { return nil }
        let rgba = Data(bytesNoCopy: bytes, count: raster.length, deallocator: .custom { pointer, count in
            pilotclaw_image_release(pointer.assumingMemoryBound(to: UInt8.self), count)
        })
        self.init(width: Int(raster.width), height: Int(raster.height), rgba: rgba, orientation: raster.orientation)
    }

    package static func canDecode(_ data: Data) -> Bool {
        data.withUnsafeBytes { bytes in
            pilotclaw_image_probe(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count) == 1
        }
    }

    package static func decode(_ data: Data, maximum: UInt32 = 0, transform: Bool = false) -> CGImage? {
        var output = PilotClawRasterBuffer()
        let status = data.withUnsafeBytes { bytes in
            pilotclaw_image_decode(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count,
                                   maximum, transform ? 1 : 0, &output)
        }
        return status == 1 ? CGImage(output) : nil
    }

    package struct GIF: Sendable {
        package let frames: [(image: CGImage, delay: Double?)]
        package let loopCount: Int?
    }

    package static func decodeGIF(_ data: Data) -> GIF? {
        var count = 0
        var loopCount: Int32 = -1
        guard let gif = data.withUnsafeBytes({ bytes in
            pilotclaw_gif_create(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count, &count, &loopCount)
        }) else { return nil }
        defer { pilotclaw_gif_release(gif) }

        var frames: [(image: CGImage, delay: Double?)] = []
        frames.reserveCapacity(count)
        for _ in 0..<count {
            var output = PilotClawRasterBuffer()
            var delay: Int32 = -1
            guard pilotclaw_gif_next(gif, &delay, &output) == 1, let image = CGImage(output) else { return nil }
            frames.append((image, delay < 0 ? nil : Double(delay) / 100))
        }
        return GIF(frames: frames, loopCount: loopCount < 0 ? nil : Int(loopCount))
    }

    package func thumbnail(maximum: UInt32) -> CGImage? {
        guard maximum > 0, max(width, height) > maximum else { return self }
        var output = PilotClawRasterBuffer()
        let status = rgba.withUnsafeBytes { bytes in
            pilotclaw_image_thumbnail(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count,
                                      UInt32(width), UInt32(height), maximum, &output)
        }
        return status == 1 ? CGImage(output) : nil
    }

    package func encode(orientation: UInt8, jpegQuality: UInt8 = 0) -> (data: Data, width: Int, height: Int)? {
        var output = PilotClawRasterBuffer()
        let status = rgba.withUnsafeBytes { bytes in
            pilotclaw_image_encode(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count,
                                   UInt32(width), UInt32(height), orientation, jpegQuality, &output)
        }
        guard status == 1, let bytes = output.data else { return nil }
        let data = Data(bytesNoCopy: bytes, count: output.length, deallocator: .custom { pointer, count in
            pilotclaw_image_release(pointer.assumingMemoryBound(to: UInt8.self), count)
        })
        return (data, Int(output.width), Int(output.height))
    }
}
#endif
