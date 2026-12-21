#if os(WASI)
import SwiftOpenUI
import PilotClawRuntime

@MainActor
protocol PreviewForm {
    var formContent: any View { get }
}

extension SwiftOpenUI.Form: PreviewForm {
    var formContent: any View { content }
}

@MainActor
protocol PreviewSection {
    var sectionContent: any View { get }
    var sectionHeader: (any View)? { get }
    var sectionFooter: (any View)? { get }
}

extension SwiftOpenUI.Section: PreviewSection {
    var sectionContent: any View { content }
    var sectionHeader: (any View)? { headerView ?? header.map { AnyView(Text($0)) } }
    var sectionFooter: (any View)? { footerView ?? footer.map { AnyView(Text($0)) } }
}

extension SwiftOpenUI.Section {
    public init<Header: View>(header: Header, @ViewBuilder content: () -> Content) {
        self.init(content: content, header: { header })
    }

    public init<Footer: View>(footer: Footer, @ViewBuilder content: () -> Content) {
        self.init(content: content, footer: { footer })
    }

    public init<Header: View, Footer: View>(header: Header, footer: Footer, @ViewBuilder content: () -> Content) {
        self.init(content: content, header: { header }, footer: { footer })
    }
}

@MainActor
protocol PreviewSlider {
    var sliderLabel: any View { get }
    var minimumLabel: any View { get }
    var maximumLabel: any View { get }
    var range: SliderRange { get }
    func handle(_ event: SliderEvent)
}

public struct Slider<Label: View, ValueLabel: View>: View {
    public typealias Body = Never

    private let label: Label
    private let minimumValueLabel: ValueLabel
    private let maximumValueLabel: ValueLabel
    private let readRange: () -> SliderRange
    private let setValue: (Double) -> Void
    private let onEditingChanged: (Bool) -> Void

    public var body: Never { fatalError("Slider is a primitive view") }

    public init<V: BinaryFloatingPoint>(
        value: Binding<V>, in bounds: ClosedRange<V> = 0...1,
        @ViewBuilder label: () -> Label,
        @ViewBuilder minimumValueLabel: () -> ValueLabel,
        @ViewBuilder maximumValueLabel: () -> ValueLabel,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint {
        self.init(value: value, bounds: bounds, step: nil,
                  label: label(), minimum: minimumValueLabel(), maximum: maximumValueLabel(),
                  onEditingChanged: onEditingChanged)
    }

    public init<V: BinaryFloatingPoint>(
        value: Binding<V>, in bounds: ClosedRange<V>, step: V.Stride,
        @ViewBuilder label: () -> Label,
        @ViewBuilder minimumValueLabel: () -> ValueLabel,
        @ViewBuilder maximumValueLabel: () -> ValueLabel,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint {
        self.init(value: value, bounds: bounds, step: Double(step),
                  label: label(), minimum: minimumValueLabel(), maximum: maximumValueLabel(),
                  onEditingChanged: onEditingChanged)
    }

    private init<V: BinaryFloatingPoint>(
        value: Binding<V>, bounds: ClosedRange<V>, step: Double?,
        label: Label, minimum: ValueLabel, maximum: ValueLabel, onEditingChanged: @escaping (Bool) -> Void
    ) {
        self.label = label
        minimumValueLabel = minimum
        maximumValueLabel = maximum
        self.onEditingChanged = onEditingChanged
        // Limit the DOM range to finite numbers and keep a finite span.
        let limit = Double.greatestFiniteMagnitude / 2
        let lower = min(max(Double(bounds.lowerBound), -limit), limit)
        let upper = min(max(Double(bounds.upperBound), lower), limit)
        let stride = step.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        readRange = {
            let current = Double(value.wrappedValue)
            return SliderRange(minimum: lower, maximum: upper,
                               value: current.isNaN ? lower : min(max(current, lower), upper), step: stride)
        }
        setValue = { candidate in
            guard candidate.isFinite else { return }
            let next = min(max(V(candidate), bounds.lowerBound), bounds.upperBound)
            if next != value.wrappedValue { value.wrappedValue = next }
        }
    }
}

extension Slider where ValueLabel == EmptyView {
    public init<V: BinaryFloatingPoint>(
        value: Binding<V>, in bounds: ClosedRange<V> = 0...1,
        @ViewBuilder label: () -> Label, onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint {
        self.init(value: value, bounds: bounds, step: nil, label: label(),
                  minimum: EmptyView(), maximum: EmptyView(), onEditingChanged: onEditingChanged)
    }

    public init<V: BinaryFloatingPoint>(
        value: Binding<V>, in bounds: ClosedRange<V>, step: V.Stride,
        @ViewBuilder label: () -> Label, onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint {
        self.init(value: value, bounds: bounds, step: Double(step), label: label(),
                  minimum: EmptyView(), maximum: EmptyView(), onEditingChanged: onEditingChanged)
    }
}

extension Slider where Label == EmptyView, ValueLabel == EmptyView {
    public init<V: BinaryFloatingPoint>(
        value: Binding<V>, in bounds: ClosedRange<V> = 0...1, onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint {
        self.init(value: value, in: bounds, label: { EmptyView() }, onEditingChanged: onEditingChanged)
    }

    public init<V: BinaryFloatingPoint>(
        value: Binding<V>, in bounds: ClosedRange<V>, step: V.Stride, onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint {
        self.init(value: value, in: bounds, step: step, label: { EmptyView() }, onEditingChanged: onEditingChanged)
    }
}

extension Slider: PreviewSlider {
    var sliderLabel: any View { label }
    var minimumLabel: any View { minimumValueLabel }
    var maximumLabel: any View { maximumValueLabel }
    var range: SliderRange { readRange() }

    func handle(_ event: SliderEvent) {
        switch event.kind {
        case .begin: onEditingChanged(true)
        case .end, .cancel: onEditingChanged(false)
        case .set:
            if let value = event.position { setValue(value) }
        default: break
        }
    }
}

@MainActor
protocol PreviewStepper {
    var stepperLabel: any View { get }
    func stepAction(increment: Bool) -> (@MainActor () -> Void)?
}

public struct Stepper<Label: View>: View {
    public typealias Body = Never

    private let label: Label
    private let action: (Bool) -> (() -> Void)?
    private let onEditingChanged: (Bool) -> Void

    public var body: Never { fatalError("Stepper is a primitive view") }

    public init<V: Strideable>(
        value: Binding<V>, step: V.Stride = 1,
        @ViewBuilder label: () -> Label, onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self.init(value: value, bounds: nil, step: step, label: label(), onEditingChanged: onEditingChanged)
    }

    public init<V: Strideable>(
        value: Binding<V>, in bounds: ClosedRange<V>, step: V.Stride = 1,
        @ViewBuilder label: () -> Label, onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self.init(value: value, bounds: bounds, step: step, label: label(), onEditingChanged: onEditingChanged)
    }

    public init(
        onIncrement: (() -> Void)?, onDecrement: (() -> Void)?,
        @ViewBuilder label: () -> Label, onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self.label = label()
        self.onEditingChanged = onEditingChanged
        action = { increment in increment ? onIncrement : onDecrement }
    }

    private init<V: Strideable>(
        value: Binding<V>, bounds: ClosedRange<V>?, step: V.Stride, label: Label,
        onEditingChanged: @escaping (Bool) -> Void
    ) {
        self.label = label
        self.onEditingChanged = onEditingChanged
        action = { increment in
            let current = value.wrappedValue
            guard step > 0 else { return nil }
            let candidate: V?
            if let integer = current as? any FixedWidthInteger, let stride = step as? any BinaryInteger {
                candidate = advanceInteger(integer, by: stride, increment: increment) as? V
            } else {
                candidate = current.advanced(by: increment ? step : -step)
            }
            guard let candidate, increment ? candidate > current : candidate < current,
                  bounds?.contains(candidate) ?? true else { return nil }
            return { value.wrappedValue = candidate }
        }
    }
}

extension Stepper where Label == Text {
    public init<S: StringProtocol, V: Strideable>(
        _ title: S, value: Binding<V>, step: V.Stride = 1,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self.init(value: value, step: step, label: { Text(String(title)) }, onEditingChanged: onEditingChanged)
    }

    public init<S: StringProtocol, V: Strideable>(
        _ title: S, value: Binding<V>, in bounds: ClosedRange<V>, step: V.Stride = 1,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self.init(value: value, in: bounds, step: step, label: { Text(String(title)) }, onEditingChanged: onEditingChanged)
    }

    public init<S: StringProtocol>(
        _ title: S, onIncrement: (() -> Void)?, onDecrement: (() -> Void)?,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self.init(onIncrement: onIncrement, onDecrement: onDecrement, label: { Text(String(title)) },
                  onEditingChanged: onEditingChanged)
    }
}

extension Stepper: PreviewStepper {
    var stepperLabel: any View { label }

    func stepAction(increment: Bool) -> (@MainActor () -> Void)? {
        guard action(increment) != nil else { return nil }
        return {
            onEditingChanged(true)
            action(increment)?()
            onEditingChanged(false)
        }
    }
}

private func advanceInteger<I: FixedWidthInteger, S: BinaryInteger>(_ value: I, by step: S, increment: Bool) -> I? {
    guard let amount = I.Magnitude(exactly: step) else { return nil }
    // Compare in the unsigned bit pattern so the full distance to either limit fits.
    let bits = I.Magnitude(truncatingIfNeeded: value)
    let limit = I.Magnitude(truncatingIfNeeded: increment ? I.max : I.min)
    let distance = increment ? limit &- bits : bits &- limit
    guard amount <= distance else { return nil }
    return I(truncatingIfNeeded: increment ? bits &+ amount : bits &- amount)
}
#endif
