#if os(WASI)
import Foundation

struct BitmapUpload: Encodable {
    let id: UInt32
    let width: UInt32
    let height: UInt32
    let scale: Double
    let png: String
}

@MainActor
package enum PreviewBitmaps {
    private struct Bitmap {
        let id: UInt32
        let size: [Double]

        var path: String { "pilotclaw:bitmap/\(id)" }
    }

    private nonisolated static let prefix = "pilotclaw:encoded-png/"
    private static var nextID: UInt32 = 1
    private static var previous: [String: Bitmap] = [:]
    private static var visible: [String: Bitmap] = [:]
    private static var uploads: [BitmapUpload] = []

    package nonisolated static func reference(_ png: Data, width: Int, height: Int, scale: Double) -> String {
        "\(prefix)\(width)/\(height)/\(scale)/\(png.base64EncodedString())"
    }

    package nonisolated static var invalidReference: String { prefix }

    static func beginFrame() {
        visible.removeAll(keepingCapacity: true)
        uploads.removeAll(keepingCapacity: true)
    }

    static func finishFrame() -> (ids: [UInt32]?, uploads: [BitmapUpload]?) {
        previous = visible
        return (visible.isEmpty ? nil : visible.values.map(\.id).sorted(), uploads.isEmpty ? nil : uploads)
    }

    static var layoutSizes: [String: [Double]] {
        Dictionary(uniqueKeysWithValues: visible.values.map { ($0.path, $0.size) })
    }

    package static func resource(_ path: String) throws -> String {
        guard path.hasPrefix(prefix) else { return PreviewAssets.resource(path) }
        if let bitmap = visible[path] ?? previous[path] {
            visible[path] = bitmap
            return bitmap.path
        }
        let parts = path.dropFirst(prefix.count).split(separator: "/", maxSplits: 3)
        guard parts.count == 4,
              let width = UInt32(parts[0]), width > 0,
              let height = UInt32(parts[1]), height > 0,
              let scale = Double(parts[2]), scale.isFinite, scale > 0,
              (Double(width) / scale).isFinite, (Double(height) / scale).isFinite,
              nextID < .max else {
            throw PreviewFailure("Could not register the in-memory image.")
        }
        let id = nextID
        nextID += 1
        let bitmap = Bitmap(id: id, size: [Double(width) / scale, Double(height) / scale])
        visible[path] = bitmap
        uploads.append(BitmapUpload(id: id, width: width, height: height, scale: scale, png: String(parts[3])))
        return bitmap.path
    }
}
#endif
