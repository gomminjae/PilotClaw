#if os(WASI)
import CoreGraphics
import Foundation
import PilotClawRuntime
import SwiftOpenUI

public struct DatePickerComponents: OptionSet, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let date = Self(rawValue: 1)
    public static let hourAndMinute = Self(rawValue: 2)
}

public struct DatePicker<Label: View>: View {
    public typealias Body = Never
    public typealias Components = DatePickerComponents

    private let label: Label
    private let selection: Binding<Date>
    private let components: Components
    private let minimum: Date?
    private let maximum: Date?

    public var body: Never { fatalError("DatePicker is a primitive view") }

    public init(selection: Binding<Date>, displayedComponents: Components = [.date, .hourAndMinute],
                @ViewBuilder label: () -> Label) {
        self.init(selection: selection, minimum: nil, maximum: nil, components: displayedComponents, label: label())
    }

    public init(selection: Binding<Date>, in bounds: ClosedRange<Date>,
                displayedComponents: Components = [.date, .hourAndMinute], @ViewBuilder label: () -> Label) {
        self.init(selection: selection, minimum: bounds.lowerBound, maximum: bounds.upperBound,
                  components: displayedComponents, label: label())
    }

    public init(selection: Binding<Date>, in bounds: PartialRangeFrom<Date>,
                displayedComponents: Components = [.date, .hourAndMinute], @ViewBuilder label: () -> Label) {
        self.init(selection: selection, minimum: bounds.lowerBound, maximum: nil,
                  components: displayedComponents, label: label())
    }

    public init(selection: Binding<Date>, in bounds: PartialRangeThrough<Date>,
                displayedComponents: Components = [.date, .hourAndMinute], @ViewBuilder label: () -> Label) {
        self.init(selection: selection, minimum: nil, maximum: bounds.upperBound,
                  components: displayedComponents, label: label())
    }

    private init(selection: Binding<Date>, minimum: Date?, maximum: Date?, components: Components, label: Label) {
        self.selection = selection
        self.minimum = minimum
        self.maximum = maximum
        self.components = components
        self.label = label
    }
}

extension DatePicker where Label == Text {
    public init<S: StringProtocol>(_ title: S, selection: Binding<Date>,
                                   displayedComponents: Components = [.date, .hourAndMinute]) {
        self.init(selection: selection, displayedComponents: displayedComponents) { Text(String(title)) }
    }

    public init<S: StringProtocol>(_ title: S, selection: Binding<Date>, in bounds: ClosedRange<Date>,
                                   displayedComponents: Components = [.date, .hourAndMinute]) {
        self.init(selection: selection, in: bounds, displayedComponents: displayedComponents) { Text(String(title)) }
    }

    public init<S: StringProtocol>(_ title: S, selection: Binding<Date>, in bounds: PartialRangeFrom<Date>,
                                   displayedComponents: Components = [.date, .hourAndMinute]) {
        self.init(selection: selection, in: bounds, displayedComponents: displayedComponents) { Text(String(title)) }
    }

    public init<S: StringProtocol>(_ title: S, selection: Binding<Date>, in bounds: PartialRangeThrough<Date>,
                                   displayedComponents: Components = [.date, .hourAndMinute]) {
        self.init(selection: selection, in: bounds, displayedComponents: displayedComponents) { Text(String(title)) }
    }
}

public struct CompactDatePickerStyle {
    public static var compact: Self { Self() }
    public init() {}
}

public struct DefaultDatePickerStyle {
    public static var automatic: Self { Self() }
    public init() {}
}

extension View {
    // Compact is the preview's automatic style.
    public func datePickerStyle(_ style: CompactDatePickerStyle) -> some View { self }
    public func datePickerStyle(_ style: DefaultDatePickerStyle) -> some View { self }
}

private struct FormTimeZoneKey: EnvironmentKey {
    static var defaultValue: TimeZone { .current }
}

extension EnvironmentValues {
    public var timeZone: TimeZone {
        get { self[FormTimeZoneKey.self] }
        set { self[FormTimeZoneKey.self] = newValue }
    }
}

@MainActor
protocol PreviewPickerInput {
    var pickerLabel: any View { get }
    var fallbackLabel: String { get }
    var pickerInput: PickerInput { get }
    func edit(_ value: String)
}

extension DatePicker: PreviewPickerInput {
    var pickerLabel: any View { label }
    var fallbackLabel: String { "Date" }

    private var format: DateInputFormat {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = getCurrentEnvironment().timeZone
        return DateInputFormat(calendar: calendar, components: components)
    }

    var pickerInput: PickerInput {
        let format = format
        let date = clamped(selection.wrappedValue)
        // A time-only edit keeps the selected day. Bounds on other days
        // cannot constrain that day's time-of-day input.
        func bound(_ dateBound: Date?) -> String? {
            guard let dateBound,
                  format.kind != .time || format.calendar.isDate(dateBound, inSameDayAs: date) else { return nil }
            return format.string(from: dateBound)
        }
        return PickerInput(kind: format.kind, value: format.string(from: date) ?? "",
                           minimum: bound(minimum), maximum: bound(maximum))
    }

    func edit(_ value: String) {
        let format = format
        let date = clamped(selection.wrappedValue)
        guard let updated = format.date(from: value, keepingComponentsOf: date) else { return }
        let next = clamped(updated)
        if format.string(from: next) == value, next != selection.wrappedValue {
            selection.wrappedValue = next
        }
    }

    private func clamped(_ date: Date) -> Date {
        if let minimum, date < minimum { return minimum }
        if let maximum, date > maximum { return maximum }
        return date
    }
}

private struct DateInputFormat {
    let calendar: Calendar
    let components: DatePickerComponents

    private var hasDate: Bool { components.contains(.date) || !components.contains(.hourAndMinute) }
    private var hasTime: Bool { components.contains(.hourAndMinute) }

    var kind: PickerInput.Kind {
        if hasDate { return hasTime ? .dateTime : .date }
        return .time
    }

    func string(from date: Date) -> String? {
        let parts = calendar.dateComponents([.era, .year, .month, .day, .hour, .minute], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day,
              let hour = parts.hour, let minute = parts.minute, parts.era == 1 else { return nil }
        func padded(_ value: Int, digits: Int = 2) -> String {
            let string = String(value)
            return String(repeating: "0", count: max(0, digits - string.count)) + string
        }
        let dayString = "\(padded(year, digits: 4))-\(padded(month))-\(padded(day))"
        let timeString = "\(padded(hour)):\(padded(minute))"
        if hasDate { return hasTime ? "\(dayString)T\(timeString)" : dayString }
        return timeString
    }

    func date(from value: String, keepingComponentsOf date: Date) -> Date? {
        guard value.utf8.count <= 24, string(from: date) != value else { return nil }
        var parts = calendar.dateComponents([.era, .year, .month, .day, .hour, .minute, .second, .nanosecond], from: date)
        let fields = value.split(separator: "T", omittingEmptySubsequences: false)
        guard fields.count == (hasDate && hasTime ? 2 : 1) else { return nil }
        if hasDate {
            let day = fields[0].split(separator: "-")
            guard day.count == 3, let year = Int(day[0]), let month = Int(day[1]), let date = Int(day[2]),
                  (1...999_999).contains(year), (1...12).contains(month), (1...31).contains(date) else { return nil }
            (parts.year, parts.month, parts.day) = (year, month, date)
        }
        if hasTime {
            let time = fields[hasDate ? 1 : 0].split(separator: ":")
            guard time.count == 2, let hour = Int(time[0]), let minute = Int(time[1]),
                  (0...23).contains(hour), (0...59).contains(minute) else { return nil }
            (parts.hour, parts.minute) = (hour, minute)
        }
        guard let result = calendar.date(from: parts), string(from: result) == value else { return nil }
        return result
    }
}

public struct ColorPicker<Label: View>: View {
    public typealias Body = Never

    private let label: Label
    private let selection: Binding<Color>
    let supportsOpacity: Bool

    public var body: Never { fatalError("ColorPicker is a primitive view") }

    public init(selection: Binding<Color>, supportsOpacity: Bool = true, @ViewBuilder label: () -> Label) {
        self.selection = selection
        self.supportsOpacity = supportsOpacity
        self.label = label()
    }

    public init(selection: Binding<CGColor>, supportsOpacity: Bool = true, @ViewBuilder label: () -> Label) {
        let binding = Binding<Color>(get: {
            let rgba = selection.wrappedValue.rgbaComponents
            return Color(red: Double(rgba.x) / 255, green: Double(rgba.y) / 255,
                         blue: Double(rgba.z) / 255, opacity: Double(rgba.w) / 255)
        }, set: { color in
            selection.wrappedValue = CGColor(red: color.red, green: color.green, blue: color.blue, alpha: color.alpha)
        })
        self.init(selection: binding, supportsOpacity: supportsOpacity, label: label)
    }
}

extension ColorPicker where Label == Text {
    public init<S: StringProtocol>(_ title: S, selection: Binding<Color>, supportsOpacity: Bool = true) {
        self.init(selection: selection, supportsOpacity: supportsOpacity) { Text(String(title)) }
    }

    public init<S: StringProtocol>(_ title: S, selection: Binding<CGColor>, supportsOpacity: Bool = true) {
        self.init(selection: selection, supportsOpacity: supportsOpacity) { Text(String(title)) }
    }
}

@MainActor
protocol PreviewColorPicker: PreviewPickerInput {
    var opacityBinding: Binding<Double>? { get }
}

extension ColorPicker: PreviewColorPicker {
    var pickerLabel: any View { label }
    var fallbackLabel: String { "Color" }

    var pickerInput: PickerInput {
        let color = selection.wrappedValue
        let components = [color.red, color.green, color.blue].map { component in
            let byte = Int((component.isFinite ? component : 0) * 255 + 0.5)
            let hex = String(byte, radix: 16)
            return hex.count == 1 ? "0" + hex : hex
        }
        return PickerInput(kind: .color, value: "#" + components.joined())
    }

    var opacityBinding: Binding<Double>? {
        guard supportsOpacity else { return nil }
        return Binding(get: { selection.wrappedValue.alpha }, set: { opacity in
            selection.wrappedValue = selection.wrappedValue.opacity(opacity)
        })
    }

    func edit(_ value: String) {
        guard value.utf8.count == 7, value.first == "#",
              value.dropFirst().utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) })
        else { return }
        let alpha = supportsOpacity ? selection.wrappedValue.alpha : 1
        let color = Color(hex: value).opacity(alpha)
        if color != selection.wrappedValue { selection.wrappedValue = color }
    }
}
#endif
