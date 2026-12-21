#if os(WASI)
import PilotClawRuntime
import SwiftOpenUI

public enum DynamicTypeSize: CaseIterable, Comparable, Hashable, Sendable {
    case xSmall, small, medium, large, xLarge, xxLarge, xxxLarge
    case accessibility1, accessibility2, accessibility3, accessibility4, accessibility5

    public var isAccessibilitySize: Bool { self >= .accessibility1 }

    // Both the UIKit metric rows and the browser preference use this size order.
    var metricIndex: Int { Self.allCases.firstIndex(of: self)! }
}

private struct DynamicTypeSizeKey: EnvironmentKey {
    static var defaultValue: DynamicTypeSize {
        let index = Int(PreviewPreferences.dynamicTypeSize) - 1
        return DynamicTypeSize.allCases.indices.contains(index) ? DynamicTypeSize.allCases[index] : .large
    }
}

extension EnvironmentValues {
    public var dynamicTypeSize: DynamicTypeSize {
        get { self[DynamicTypeSizeKey.self] }
        set { self[DynamicTypeSizeKey.self] = newValue }
    }
}

extension View {
    public func dynamicTypeSize(_ size: DynamicTypeSize) -> some View {
        environment(\.dynamicTypeSize, size)
    }

    public func dynamicTypeSize<Range: RangeExpression>(_ range: Range) -> some View
        where Range.Bound == DynamicTypeSize
    {
        let allowed = DynamicTypeSize.allCases.filter { range.contains($0) }
        return DynamicTypeRangeView(content: self, minimum: allowed.first, maximum: allowed.last)
    }
}

private struct DynamicTypeRangeView<Content: View>: View, PreviewEnvironmentModifier {
    let content: Content
    let minimum: DynamicTypeSize?
    let maximum: DynamicTypeSize?

    var body: Never { fatalError("DynamicTypeRangeView is a primitive view") }
    var environmentContent: any View { content }

    func applying(to environment: EnvironmentValues) -> EnvironmentValues {
        guard let minimum, let maximum else { return environment }
        let size = min(max(environment.dynamicTypeSize, minimum), maximum)
        return environment.setting(\.dynamicTypeSize, to: size)
    }
}

@propertyWrapper
public struct ScaledMetric<Value: BinaryFloatingPoint> {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let value: Value
    private let textStyle: Font.TextStyle

    public init(wrappedValue: Value) {
        self.init(wrappedValue: wrappedValue, relativeTo: .body)
    }

    public init(wrappedValue: Value, relativeTo textStyle: Font.TextStyle) {
        value = wrappedValue
        self.textStyle = textStyle
    }

    public var wrappedValue: Value {
        value * Value(textStyle.scale(for: dynamicTypeSize))
    }
}
#endif
