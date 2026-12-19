#if os(WASI)
import PilotClawRuntime
import SwiftOpenUI

public enum LayoutDirection: Sendable {
    case leftToRight, rightToLeft
}

private struct LayoutDirectionKey: EnvironmentKey {
    static let defaultValue = LayoutDirection.leftToRight
}

extension EnvironmentValues {
    public var layoutDirection: LayoutDirection {
        get { self[LayoutDirectionKey.self] }
        set { self[LayoutDirectionKey.self] = newValue }
    }
}

public struct AnyTransition: Sendable {
    private var horizontal = 0
    private var vertical = 0
    private var fades = false

    public static let identity = Self()
    public static let opacity = Self(fades: true)

    public static func move(edge: Edge) -> Self {
        switch edge {
        case .top: Self(vertical: -1)
        case .bottom: Self(vertical: 1)
        case .leading: Self(horizontal: -1)
        case .trailing: Self(horizontal: 1)
        default: .identity
        }
    }

    public func combined(with other: Self) -> Self {
        Self(horizontal: horizontal + other.horizontal, vertical: vertical + other.vertical,
             fades: fades || other.fades)
    }

    func previewSpec(in direction: LayoutDirection) -> TransitionSpec {
        TransitionSpec(x: direction == .rightToLeft ? -horizontal : horizontal, y: vertical, fades: fades)
    }
}

@MainActor
protocol PreviewTransition {
    var transitionContent: any View { get }
    var transition: AnyTransition { get }
}

private struct TransitionView<Content: View>: View, PreviewTransition {
    let content: Content
    let transition: AnyTransition

    var transitionContent: any View { content }
    var body: Never { fatalError("TransitionView is a primitive view") }
}

@MainActor
protocol PreviewAnimationScope {
    var animationContent: any View { get }
    var animation: Animation? { get }
    var observedValue: Any { get }
    func matches(_ previous: Any) -> Bool
}

private struct ValueAnimationView<Content: View>: View, PreviewAnimationScope {
    let content: Content
    let animation: Animation?
    let value: any Equatable

    var animationContent: any View { content }
    var observedValue: Any { value }
    func matches(_ previous: Any) -> Bool { equal(value, to: previous) }
    var body: Never { fatalError("ValueAnimationView is a primitive view") }

    private func equal<Value: Equatable>(_ value: Value, to previous: Any) -> Bool {
        (previous as? Value).map { $0 == value } ?? false
    }
}

extension View {
    public func transition(_ transition: AnyTransition) -> some View {
        TransitionView(content: self, transition: transition)
    }

    // The concrete existential is preferred over SwiftOpenUI's generic overload.
    // The wrapper opens it when comparing values using their Equatable conformance.
    public func animation(_ animation: Animation?, value: any Equatable) -> some View {
        ValueAnimationView(content: self, animation: animation, value: value)
    }

    // A typed optional would otherwise favor the upstream generic over existential conversion.
    public func animation<Value: Equatable>(_ animation: Animation?, value: Value?) -> some View {
        ValueAnimationView(content: self, animation: animation, value: value)
    }
}

@MainActor
protocol PreviewUnconditionalAnimation {
    var animationContent: any View { get }
    var animation: Animation? { get }
}

extension AnimatedView: PreviewUnconditionalAnimation {
    var animationContent: any View { content }
}
#endif
