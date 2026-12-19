#if os(WASI)
import Foundation
import PilotClawLayoutABI

@MainActor
package enum PreviewLayout {
    private struct Request: Encodable {
        let root: Element
        let width: CGFloat?
        let height: CGFloat?
        let images: [String: [Double]]
    }

    package static func measure(_ root: Element, in size: CGSize) throws -> CGSize {
        let images = PreviewAssets.layoutSizes
            .merging(PreviewBitmaps.layoutSizes) { _, latest in latest }
            .merging(PreviewRemoteImages.layoutSizes) { _, latest in latest }
        let input = try JSONEncoder().encode(Request(root: root, width: proposal(size.width),
                                                      height: proposal(size.height), images: images))
        var size = [0.0, 0.0]
        let status = input.withUnsafeBytes { source in
            size.withUnsafeMutableBufferPointer { output in
                pilotclaw_layout_fit(source.bindMemory(to: UInt8.self).baseAddress, source.count, output.baseAddress)
            }
        }
        guard status == 0 else { throw PreviewFailure("Could not measure the hosted SwiftUI content.") }
        return CGSize(width: size[0], height: size[1])
    }

    private static func proposal(_ length: CGFloat) -> CGFloat? {
        guard length.isFinite, length != .greatestFiniteMagnitude else { return nil }
        return max(0, length)
    }
}
#endif
