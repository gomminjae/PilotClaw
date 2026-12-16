#if os(WASI)
import Foundation

public final class CGColor: Sendable {
    package let rgbaComponents: SIMD4<UInt8>

    public convenience init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        self.init(rgbaComponents: SIMD4(Self.byte(red), Self.byte(green), Self.byte(blue), Self.byte(alpha)))
    }

    package init(rgbaComponents: SIMD4<UInt8>) {
        self.rgbaComponents = rgbaComponents
    }

    package static func byte(_ component: CGFloat) -> UInt8 {
        UInt8(component.isFinite ? (max(0, min(1, component)) * 255).rounded() : 0)
    }
}
#endif
