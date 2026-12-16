#if os(WASI)
import Foundation
import PilotClawRuntime

public struct UIFont: Sendable {
    public enum Weight: Sendable {
        case ultraLight, thin, light, regular, medium, semibold, bold, heavy, black

        fileprivate var number: UInt16 {
            switch self {
            case .ultraLight: 100
            case .thin: 200
            case .light: 300
            case .regular: 400
            case .medium: 500
            case .semibold: 600
            case .bold: 700
            case .heavy: 800
            case .black: 900
            }
        }
    }

    public let pointSize: CGFloat
    package let previewName: String?
    package let previewWeight: UInt16?

    public var fontName: String { previewName ?? ".System" }

    public init?(name: String, size: CGFloat) {
        guard PreviewFonts.contains(name) else { return nil }
        self.init(size: size, name: name)
    }

    public static func systemFont(ofSize size: CGFloat, weight: Weight = .regular) -> Self {
        Self(size: size, weight: weight.number)
    }

    public static func boldSystemFont(ofSize size: CGFloat) -> Self {
        .systemFont(ofSize: size, weight: .bold)
    }

    public func withSize(_ fontSize: CGFloat) -> Self {
        Self(size: fontSize, name: previewName, weight: previewWeight)
    }

    private init(size: CGFloat, name: String? = nil, weight: UInt16? = nil) {
        self.pointSize = size
        self.previewName = name
        self.previewWeight = weight
    }
}
#endif
