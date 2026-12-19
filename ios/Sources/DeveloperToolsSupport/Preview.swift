#if os(WASI)
import struct Foundation.CGFloat
import protocol SwiftOpenUI.View

public protocol PreviewRegistry {
    static var fileID: String { get }
    static var line: Int { get }
    static var column: Int { get }

    @MainActor static func makePreview() throws -> Preview
}

@MainActor
public struct Preview {
    public enum ViewTraits {}

    public enum Layout: Equatable, Sendable {
        case device
        case sizeThatFits
        case fixed(width: CGFloat, height: CGFloat)
    }

    public let name: String?
    /// Layout traits in declaration order, including the contents of grouped traits.
    public let layoutTraits: [Layout]
    private let body: @MainActor () -> any View

    public init(
        _ name: String? = nil,
        traits: PreviewTrait<ViewTraits>...,
        body: @escaping @MainActor () -> any View
    ) {
        self.name = name
        self.layoutTraits = traits.flatMap(\.layouts)
        self.body = body
    }

    public func makeView() -> any View {
        body()
    }
}

@MainActor
public struct PreviewTrait<T>: Sendable {
    fileprivate let layouts: [Preview.Layout]

    public init(_ traits: Self...) {
        layouts = traits.flatMap(\.layouts)
    }

    private init(layout: Preview.Layout) {
        layouts = [layout]
    }
}

extension PreviewTrait where T == Preview.ViewTraits {
    public static var defaultLayout: Self { Self(layout: .device) }
    public static var sizeThatFitsLayout: Self { Self(layout: .sizeThatFits) }

    public static func fixedLayout(width: CGFloat, height: CGFloat) -> Self {
        Self(layout: .fixed(width: width, height: height))
    }
}
#endif
