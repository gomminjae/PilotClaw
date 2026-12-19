#if os(WASI)
import SwiftOpenUI

private struct LineLimitKey: EnvironmentKey {
    static let defaultValue: Int? = nil
}

extension EnvironmentValues {
    public var lineLimit: Int? {
        get { self[LineLimitKey.self] }
        set { self[LineLimitKey.self] = newValue }
    }
}

extension LineLimitView: PreviewEnvironmentModifier {
    var environmentContent: any View { content }

    func applying(to environment: EnvironmentValues) -> EnvironmentValues {
        environment.setting(\.lineLimit, to: lineLimit)
    }
}

@MainActor
protocol PreviewFixedSize {
    var fixedContent: any View { get }
    var horizontal: Bool { get }
    var vertical: Bool { get }
}

extension FixedSizeView: PreviewFixedSize {
    var fixedContent: any View { content }
}

struct InlineTextFragment {
    let text: String
    let font: Font?

    func applying(_ inherited: Font) -> Self {
        Self(text: text, font: font ?? inherited)
    }
}

public protocol PreviewTextContent: View {
    var concatenatedText: ConcatenatedText { get }
}

public struct ConcatenatedText: PreviewTextContent {
    let fragments: [InlineTextFragment]

    public var concatenatedText: Self { self }
    public var body: Never { fatalError("ConcatenatedText is a primitive view") }
}

extension Text: PreviewTextContent {
    public var concatenatedText: ConcatenatedText {
        ConcatenatedText(fragments: [InlineTextFragment(text: content, font: nil)])
    }
}

extension PreviewFontView: PreviewTextContent where Content: PreviewTextContent {
    public var concatenatedText: ConcatenatedText {
        ConcatenatedText(fragments: content.concatenatedText.fragments.map { $0.applying(font ?? .body) })
    }
}

@MainActor @preconcurrency
public func + <Left: PreviewTextContent, Right: PreviewTextContent>(lhs: Left, rhs: Right) -> ConcatenatedText {
    ConcatenatedText(fragments: lhs.concatenatedText.fragments + rhs.concatenatedText.fragments)
}
#endif
