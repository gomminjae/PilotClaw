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
        guard status == 1, let bytes = output.data else { return nil }
        let rgba = Data(bytesNoCopy: bytes, count: output.length, deallocator: .custom { pointer, count in
            pilotclaw_image_release(pointer.assumingMemoryBound(to: UInt8.self), count)
        })
        return CGImage(width: Int(output.width), height: Int(output.height),
                       rgba: rgba, orientation: output.orientation)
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
