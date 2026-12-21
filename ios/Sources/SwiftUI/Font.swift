#if os(WASI)
import Foundation
import PilotClawRuntime
import SwiftOpenUI
import struct UIKit.UIFont

public struct Font: Equatable, Sendable {
    public typealias Weight = FontWeight
    public typealias Design = FontDesign

    public enum TextStyle: Sendable {
        case largeTitle, title, title2, title3, headline, body, callout, subheadline, footnote, caption, caption2

        fileprivate var size: CGFloat {
            switch self {
            case .largeTitle: 34
            case .title: 28
            case .title2: 22
            case .title3: 20
            case .headline, .body: 17
            case .callout: 16
            case .subheadline: 15
            case .footnote: 13
            case .caption: 12
            case .caption2: 11
            }
        }
    }

    public static var largeTitle: Self { .system(.largeTitle) }
    public static var title: Self { .system(.title) }
    public static var title2: Self { .system(.title2) }
    public static var title3: Self { .system(.title3) }
    public static var headline: Self { .system(.headline) }
    public static var body: Self { .system(.body) }
    public static var callout: Self { .system(.callout) }
    public static var subheadline: Self { .system(.subheadline) }
    public static var footnote: Self { .system(.footnote) }
    public static var caption: Self { .system(.caption) }
    public static var caption2: Self { .system(.caption2) }

    private let size: CGFloat
    private let name: String?
    private let weightValue: UInt16?
    private let cascade: [String?]

    private init(size: CGFloat, name: String? = nil, weight: UInt16? = nil, cascade: [String?] = []) {
        self.size = size
        self.name = name
        self.weightValue = weight
        self.cascade = cascade
    }

    public init(_ font: UIFont) {
        self.init(size: font.pointSize, name: font.previewName, weight: font.previewWeight,
                  cascade: font.previewCascade)
    }

    public static func system(size: CGFloat, weight: Weight? = nil, design: Design? = nil) -> Self {
        Self(size: size, weight: weight?.previewNumber)
    }

    public static func system(_ style: TextStyle, design: Design? = nil, weight: Weight? = nil) -> Self {
        .system(size: style.size, weight: weight ?? (style == .headline ? .semibold : nil), design: design)
    }

    public static func custom(_ name: String, size: CGFloat) -> Self {
        Self(size: size, name: name)
    }

    public static func custom(_ name: String, fixedSize: CGFloat) -> Self {
        .custom(name, size: fixedSize)
    }

    public static func custom(_ name: String, size: CGFloat, relativeTo textStyle: TextStyle) -> Self {
        .custom(name, size: size)
    }

    public func weight(_ weight: Weight) -> Self {
        Self(size: size, name: name, weight: weight.previewNumber, cascade: cascade)
    }

    public func bold() -> Self { weight(.bold) }

    init(_ font: SwiftOpenUI.Font) {
        switch font {
        case .largeTitle: self = .largeTitle
        case .title: self = .title
        case .title2: self = .title2
        case .title3: self = .title3
        case .headline: self = .headline
        case .body: self = .body
        case .callout: self = .callout
        case .subheadline: self = .subheadline
        case .footnote: self = .footnote
        case .caption: self = .caption
        case .caption2: self = .caption2
        case .custom(let size, let weight, let design):
            self = .system(size: size, weight: weight, design: design)
        }
    }

    var pointSize: CGFloat { size.isFinite && size > 0 ? size : TextStyle.body.size }

    func renderSpec(weight: Weight?) -> FontSpec {
        FontSpec(size: pointSize, name: name, weight: weight?.previewNumber ?? weightValue,
                 cascade: cascade)
    }
}

public struct PreviewFontView<Content: View>: View {
    public typealias Body = Never
    let content: Content
    let font: Font?

    public var body: Never { fatalError("PreviewFontView is a primitive view") }
}

extension View {
    // Prefer the iOS font API when the caller leaves the font type implicit.
    @_disfavoredOverload
    public func font(_ font: SwiftOpenUI.Font) -> PreviewFontView<Self> {
        PreviewFontView(content: self, font: Font(font))
    }

    public func font(_ font: Font?) -> PreviewFontView<Self> {
        PreviewFontView(content: self, font: font)
    }
}

private extension FontWeight {
    var previewNumber: UInt16 {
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
#endif
