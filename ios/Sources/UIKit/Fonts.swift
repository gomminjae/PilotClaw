#if os(WASI)
import Foundation
import PilotClawRuntime

public final class UIFontDescriptor: @unchecked Sendable {
    public struct AttributeName: RawRepresentable, Hashable, Sendable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }

        public static let name = Self(rawValue: "NSFontNameAttribute")
        public static let size = Self(rawValue: "NSFontSizeAttribute")
        public static let traits = Self(rawValue: "NSCTFontTraitsAttribute")
        public static let cascadeList = Self(rawValue: "NSCTFontCascadeListAttribute")
    }

    public struct TraitKey: RawRepresentable, Hashable, Sendable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }

        public static let weight = Self(rawValue: "NSCTFontWeightTrait")
    }

    // Like UIKit, the descriptor is immutable and accepts opaque attribute values.
    public let fontAttributes: [AttributeName: Any]

    public init(fontAttributes: [AttributeName: Any] = [:]) {
        self.fontAttributes = fontAttributes
    }

    public convenience init(name: String, size: CGFloat) {
        self.init(fontAttributes: [.name: name, .size: size])
    }

    public var postscriptName: String { name ?? "Helvetica" }
    public var pointSize: CGFloat { Self.number(object(forKey: .size)) ?? 0 }

    public func object(forKey attribute: AttributeName) -> Any? {
        fontAttributes[attribute]
    }

    public func addingAttributes(_ attributes: [AttributeName: Any] = [:]) -> UIFontDescriptor {
        UIFontDescriptor(fontAttributes: fontAttributes.merging(attributes) { _, new in new })
    }

    public func withSize(_ newPointSize: CGFloat) -> UIFontDescriptor {
        addingAttributes([.size: newPointSize])
    }

    fileprivate var name: String? { object(forKey: .name) as? String }

    fileprivate var weight: CGFloat? {
        let traits = object(forKey: .traits) as? [TraitKey: Any]
        return Self.number(traits?[.weight])
    }

    private static func number(_ value: Any?) -> CGFloat? {
        (value as? CGFloat) ?? (value as? NSNumber).map { CGFloat($0.doubleValue) }
    }
}

public struct UIFont: Sendable {
    public enum Weight: CaseIterable, Sendable {
        case ultraLight, thin, light, regular, medium, semibold, bold, heavy, black

        public var rawValue: CGFloat {
            let value: Float = switch self {
            case .ultraLight: -0.8
            case .thin: -0.6
            case .light: -0.4
            case .regular: 0
            case .medium: 0.23
            case .semibold: 0.3
            case .bold: 0.4
            case .heavy: 0.56
            case .black: 0.62
            }
            return CGFloat(value)
        }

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

    private static let systemName = ".System"

    public let fontDescriptor: UIFontDescriptor
    public var pointSize: CGFloat { fontDescriptor.pointSize }
    public var fontName: String { fontDescriptor.postscriptName }

    package var previewName: String? { fontName == Self.systemName ? nil : fontName }
    package let previewWeight: UInt16?
    package var previewCascade: [String?] {
        let descriptors = fontDescriptor.object(forKey: .cascadeList) as? [UIFontDescriptor] ?? []
        return descriptors.compactMap(\.name).map { $0 == Self.systemName ? nil : $0 }
    }

    public init?(name: String, size: CGFloat) {
        guard PreviewFonts.contains(name) else { return nil }
        self.init(describing: UIFontDescriptor(name: name, size: size))
    }

    public init(descriptor: UIFontDescriptor, size: CGFloat) {
        let inheritedSize = descriptor.pointSize
        let pointSize = if size.isFinite && size > 0 {
            size
        } else if inheritedSize.isFinite && inheritedSize > 0 {
            inheritedSize
        } else {
            CGFloat(12)
        }
        let name = descriptor.name.flatMap { PreviewFonts.contains($0) ? $0 : nil } ?? Self.systemName
        self.init(describing: descriptor.addingAttributes([.name: name, .size: pointSize]))
    }

    public static func systemFont(ofSize size: CGFloat, weight: Weight = .regular) -> Self {
        Self(describing: UIFontDescriptor(fontAttributes: [
            .name: systemName,
            .size: size,
            .traits: [UIFontDescriptor.TraitKey.weight: weight.rawValue],
        ]))
    }

    public static func boldSystemFont(ofSize size: CGFloat) -> Self {
        .systemFont(ofSize: size, weight: .bold)
    }

    public func withSize(_ fontSize: CGFloat) -> Self {
        Self(describing: fontDescriptor.withSize(fontSize))
    }

    private init(describing descriptor: UIFontDescriptor) {
        self.fontDescriptor = descriptor
        self.previewWeight = descriptor.weight.flatMap { value in
            guard value.isFinite else { return nil }
            return Weight.allCases.min { abs($0.rawValue - value) < abs($1.rawValue - value) }?.number
        }
    }
}
#endif
