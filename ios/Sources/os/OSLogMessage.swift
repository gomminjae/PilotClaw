#if os(WASI)
public enum OSLogPrivacy: Sendable {
    case auto, `public`, `private`, sensitive
}

public struct OSLogMessage: ExpressibleByStringInterpolation, Sendable {
    let text: String

    public init(stringLiteral value: String) {
        text = value
    }

    public init(stringInterpolation: OSLogInterpolation) {
        text = stringInterpolation.text
    }

    public typealias StringInterpolation = OSLogInterpolation
}

public struct OSLogInterpolation: StringInterpolationProtocol {
    fileprivate var text = ""

    public init(literalCapacity: Int, interpolationCount: Int) {
        text.reserveCapacity(literalCapacity)
    }

    public mutating func appendLiteral(_ literal: String) {
        text.append(literal)
    }

    public mutating func appendInterpolation<Value>(_ value: @autoclosure () -> Value, privacy: OSLogPrivacy = .auto) {
        let visible: Bool
        switch privacy {
        case .public:
            visible = true
        case .private, .sensitive:
            visible = false
        case .auto:
            // Check the static type so a custom value cannot become public through its description.
            switch Value.self {
            case is Int.Type, is Int8.Type, is Int16.Type, is Int32.Type, is Int64.Type,
                 is UInt.Type, is UInt8.Type, is UInt16.Type, is UInt32.Type, is UInt64.Type,
                 is Float.Type, is Double.Type, is Bool.Type:
                visible = true
            default:
                visible = false
            }
        }
        text.append(visible ? String(describing: value()) : "<private>")
    }
}
#endif
