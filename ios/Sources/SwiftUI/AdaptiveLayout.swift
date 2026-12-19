#if os(WASI)
import Foundation
import SwiftOpenUI

public enum UserInterfaceSizeClass: Sendable {
    case compact, regular
}

private struct HorizontalSizeClassKey: EnvironmentKey {
    static let defaultValue: UserInterfaceSizeClass? = nil
}

extension EnvironmentValues {
    public var horizontalSizeClass: UserInterfaceSizeClass? {
        get { self[HorizontalSizeClassKey.self] }
        set { self[HorizontalSizeClassKey.self] = newValue }
    }
}

@MainActor
protocol PreviewEnvironmentModifier {
    var environmentContent: any View { get }
    func applying(to environment: EnvironmentValues) -> EnvironmentValues
}

extension EnvironmentModifierView: PreviewEnvironmentModifier {
    var environmentContent: any View { content }

    func applying(to environment: EnvironmentValues) -> EnvironmentValues {
        environment.setting(keyPath, to: value)
    }
}

public struct HStackLayout {
    public var alignment: VerticalAlignment
    public var spacing: CGFloat?

    public init(alignment: VerticalAlignment = .center, spacing: CGFloat? = nil) {
        self.alignment = alignment
        self.spacing = spacing
    }
}

public struct VStackLayout {
    public var alignment: HorizontalAlignment
    public var spacing: CGFloat?

    public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil) {
        self.alignment = alignment
        self.spacing = spacing
    }
}

public struct AnyLayout: Sendable {
    fileprivate let axis: String
    fileprivate let crossAlignment: String
    fileprivate let stackSpacing: Double?

    public init(_ layout: HStackLayout) {
        axis = "horizontal"
        crossAlignment = layout.alignment.previewAlignment
        stackSpacing = layout.spacing.map { Double($0) }
    }

    public init(_ layout: VStackLayout) {
        axis = "vertical"
        crossAlignment = layout.alignment.previewAlignment
        stackSpacing = layout.spacing.map { Double($0) }
    }

    public func callAsFunction<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        AdaptiveStack(layout: self, content: content())
    }
}

private nonisolated struct AdaptiveStack<Content: View>: View, PreviewStack {
    let layout: AnyLayout
    let content: Content

    var axis: String { layout.axis }
    var crossAlignment: String { layout.crossAlignment }
    var stackSpacing: Double? { layout.stackSpacing }
    var stackContent: any View { content }

    var body: Never { fatalError("AdaptiveStack is a primitive view") }
}
#endif
