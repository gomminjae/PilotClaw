#if os(WASI)
import SwiftOpenUI

public struct ProgressView<Label: View, CurrentValueLabel: View>: View {
    private let configuration: ProgressViewStyleConfiguration
    private let usesDefaultStyle: Bool

    private init(configuration: ProgressViewStyleConfiguration, usesDefaultStyle: Bool = false) {
        self.configuration = configuration
        self.usesDefaultStyle = usesDefaultStyle
    }

    public init() where Label == EmptyView, CurrentValueLabel == EmptyView {
        self.init(configuration: .init())
    }

    public init(@ViewBuilder label: () -> Label) where CurrentValueLabel == EmptyView {
        self.init(configuration: .init(label: AnyView(label())))
    }

    public init<S: StringProtocol>(_ title: S) where Label == Text, CurrentValueLabel == EmptyView {
        self.init { Text(String(title)) }
    }

    public init<V: BinaryFloatingPoint>(value: V?, total: V = 1)
        where Label == EmptyView, CurrentValueLabel == EmptyView
    {
        self.init(configuration: .init(fractionCompleted: progressFraction(value, total: total)))
    }

    public init<V: BinaryFloatingPoint>(value: V?, total: V = 1, @ViewBuilder label: () -> Label)
        where CurrentValueLabel == EmptyView
    {
        self.init(configuration: .init(fractionCompleted: progressFraction(value, total: total),
                                       label: AnyView(label())))
    }

    public init<V: BinaryFloatingPoint>(value: V?, total: V = 1,
                                        @ViewBuilder label: () -> Label,
                                        @ViewBuilder currentValueLabel: () -> CurrentValueLabel) {
        self.init(configuration: .init(fractionCompleted: progressFraction(value, total: total),
                                       label: AnyView(label()), currentValueLabel: AnyView(currentValueLabel())))
    }

    public init<S: StringProtocol, V: BinaryFloatingPoint>(_ title: S, value: V?, total: V = 1)
        where Label == Text, CurrentValueLabel == EmptyView
    {
        self.init(value: value, total: total) { Text(String(title)) }
    }

    public init(_ configuration: ProgressViewStyleConfiguration)
        where Label == ProgressViewStyleConfiguration.Label, CurrentValueLabel == ProgressViewStyleConfiguration.CurrentValueLabel
    {
        self.init(configuration: configuration, usesDefaultStyle: true)
    }

    public var body: some View {
        let style = usesDefaultStyle ? DefaultProgressViewStyle() : getCurrentEnvironment().previewProgressStyle
        return AnyView(style.makeBody(configuration: configuration))
    }

    public func controlSize(_ size: ControlSize) -> some View {
        environment(\.controlSize, size)
    }
}

private func progressFraction<V: BinaryFloatingPoint>(_ value: V?, total: V) -> Double? {
    guard let value else { return nil }
    guard total > 0, !value.isNaN else { return 0 }
    if value >= total { return 1 }
    return Double(max(value, 0)) / Double(total)
}

public struct ProgressViewStyleConfiguration {
    public typealias Label = AnyView
    public typealias CurrentValueLabel = AnyView

    public let fractionCompleted: Double?
    public let label: Label?
    public let currentValueLabel: CurrentValueLabel?

    fileprivate init(fractionCompleted: Double? = nil, label: Label? = nil,
                     currentValueLabel: CurrentValueLabel? = nil) {
        self.fractionCompleted = fractionCompleted
        self.label = label
        self.currentValueLabel = currentValueLabel
    }
}

public protocol ProgressViewStyle {
    typealias Configuration = ProgressViewStyleConfiguration
    associatedtype Body: View
    @MainActor @ViewBuilder func makeBody(configuration: Configuration) -> Body
}

public struct DefaultProgressViewStyle: ProgressViewStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        PreviewProgress(configuration: configuration, circular: configuration.fractionCompleted == nil, tint: nil)
    }
}

public struct CircularProgressViewStyle: ProgressViewStyle {
    private let tint: Color?

    public init() { tint = nil }
    public init(tint: Color) { self.tint = tint }

    public func makeBody(configuration: Configuration) -> some View {
        PreviewProgress(configuration: configuration, circular: true, tint: tint)
    }
}

public struct LinearProgressViewStyle: ProgressViewStyle {
    private let tint: Color?

    public init() { tint = nil }
    public init(tint: Color) { self.tint = tint }

    public func makeBody(configuration: Configuration) -> some View {
        PreviewProgress(configuration: configuration, circular: false, tint: tint)
    }
}

extension ProgressViewStyle where Self == DefaultProgressViewStyle {
    public static var automatic: Self { Self() }
}

extension ProgressViewStyle where Self == CircularProgressViewStyle {
    public static var circular: Self { Self() }
}

extension ProgressViewStyle where Self == LinearProgressViewStyle {
    public static var linear: Self { Self() }
}

private enum ProgressStyleKey: EnvironmentKey {
    static var defaultValue: any ProgressViewStyle { DefaultProgressViewStyle() }
}

private enum TintKey: EnvironmentKey {
    static var defaultValue: Color? { nil }
}

private enum ControlSizeKey: EnvironmentKey {
    static let defaultValue: ControlSize = .regular
}

extension EnvironmentValues {
    fileprivate var previewProgressStyle: any ProgressViewStyle {
        get { self[ProgressStyleKey.self] }
        set { self[ProgressStyleKey.self] = newValue }
    }

    var previewTint: Color? {
        get { self[TintKey.self] }
        set { self[TintKey.self] = newValue }
    }

    public var controlSize: ControlSize {
        get { self[ControlSizeKey.self] }
        set { self[ControlSizeKey.self] = newValue }
    }
}

extension View {
    public func progressViewStyle<S: ProgressViewStyle>(_ style: S) -> some View {
        environment(\.previewProgressStyle, style)
    }

    public func tint(_ tint: Color?) -> some View {
        environment(\.previewTint, tint)
    }
}

struct PreviewProgress: View {
    let configuration: ProgressViewStyleConfiguration
    let circular: Bool
    let tint: Color?

    var body: Never { fatalError("PreviewProgress is a primitive view") }

    func diameter(in environment: EnvironmentValues) -> Double? {
        guard circular else { return nil }
        switch environment.controlSize {
        case .mini, .small: return 14
        case .regular: return 20
        case .large, .extraLarge: return 37
        }
    }
}
#endif
