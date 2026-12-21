#if os(WASI)
import Foundation
import PilotClawRuntime
import SwiftOpenUI
import struct UIKit.UIFont

public struct Font: Equatable, Sendable {
    public typealias Weight = FontWeight
    public typealias Design = FontDesign

    public enum TextStyle: Equatable, Sendable {
        case largeTitle, title, title2, title3, headline, body, callout, subheadline, footnote, caption, caption2

        fileprivate var size: CGFloat { pointSize(for: .large) }

        func scale(for size: DynamicTypeSize) -> CGFloat {
            pointSize(for: size) / self.size
        }

        private func pointSize(for size: DynamicTypeSize) -> CGFloat {
            // UIFont.preferredFont sizes measured on iOS 27.2 for the 12 content-size categories.
            let points: [CGFloat]
            switch self {
            case .largeTitle: points = [31, 32, 33, 34, 36, 38, 40, 44, 48, 52, 56, 60]
            case .title: points = [25, 26, 27, 28, 30, 32, 34, 38, 43, 48, 53, 58]
            case .title2: points = [19, 20, 21, 22, 24, 26, 28, 34, 39, 44, 50, 56]
            case .title3: points = [17, 18, 19, 20, 22, 24, 26, 31, 37, 43, 49, 55]
            case .headline, .body: points = [14, 15, 16, 17, 19, 21, 23, 28, 33, 40, 47, 53]
            case .callout: points = [13, 14, 15, 16, 18, 20, 22, 26, 32, 38, 44, 51]
            case .subheadline: points = [12, 13, 14, 15, 17, 19, 21, 25, 30, 36, 42, 49]
            case .footnote: points = [12, 12, 12, 13, 15, 17, 19, 23, 27, 33, 38, 44]
            case .caption: points = [11, 11, 11, 12, 14, 16, 18, 22, 26, 32, 37, 43]
            case .caption2: points = [11, 11, 11, 11, 13, 15, 17, 20, 24, 29, 34, 40]
            }
            return points[size.metricIndex]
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
    private let relativeStyle: TextStyle?

    private init(
        size: CGFloat, name: String? = nil, weight: UInt16? = nil, cascade: [String?] = [],
        relativeStyle: TextStyle? = nil
    ) {
        self.size = size
        self.name = name
        self.weightValue = weight
        self.cascade = cascade
        self.relativeStyle = relativeStyle
    }

    public init(_ font: UIFont) {
        self.init(size: font.pointSize, name: font.previewName, weight: font.previewWeight,
                  cascade: font.previewCascade)
    }

    public static func system(size: CGFloat, weight: Weight? = nil, design: Design? = nil) -> Self {
        Self(size: size, weight: weight?.previewNumber)
    }

    public static func system(_ style: TextStyle, design: Design? = nil, weight: Weight? = nil) -> Self {
        let weight = weight ?? (style == .headline ? .semibold : nil)
        return Self(size: style.size, weight: weight?.previewNumber, relativeStyle: style)
    }

    public static func custom(_ name: String, size: CGFloat) -> Self {
        .custom(name, size: size, relativeTo: .body)
    }

    public static func custom(_ name: String, fixedSize: CGFloat) -> Self {
        Self(size: fixedSize, name: name)
    }

    public static func custom(_ name: String, size: CGFloat, relativeTo textStyle: TextStyle) -> Self {
        Self(size: size, name: name, relativeStyle: textStyle)
    }

    public func weight(_ weight: Weight) -> Self {
        Self(size: size, name: name, weight: weight.previewNumber, cascade: cascade,
             relativeStyle: relativeStyle)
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

    func renderSpec(weight: Weight?, dynamicTypeSize: DynamicTypeSize) -> FontSpec {
        let baseSize = size.isFinite && size > 0 ? size : TextStyle.body.size
        let scale = relativeStyle?.scale(for: dynamicTypeSize) ?? 1
        return FontSpec(size: baseSize * scale, name: name, weight: weight?.previewNumber ?? weightValue,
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
