#if os(WASI)
import WASILibc

public struct DispatchTime: Comparable, Sendable {
    public let rawValue: UInt64
    public var uptimeNanoseconds: UInt64 { rawValue }
    public static let distantFuture = Self(uptimeNanoseconds: .max)

    public init(uptimeNanoseconds: UInt64) {
        rawValue = uptimeNanoseconds
    }

    public static func now() -> DispatchTime {
        var nanoseconds: UInt64 = 0
        // The C importer does not expose the __WASI_CLOCKID_MONOTONIC macro.
        let monotonicClock: __wasi_clockid_t = 1
        let status = __wasi_clock_time_get(monotonicClock, 1, &nanoseconds)
        precondition(status == 0, "Could not read the WASI monotonic clock.")
        return Self(uptimeNanoseconds: nanoseconds)
    }

    public static func < (lhs: DispatchTime, rhs: DispatchTime) -> Bool {
        lhs.uptimeNanoseconds < rhs.uptimeNanoseconds
    }

    private func offset(by magnitude: UInt64, subtract: Bool) -> DispatchTime {
        guard self != .distantFuture else { return self }
        let base = rawValue == 0 ? Self.now().uptimeNanoseconds : uptimeNanoseconds
        if subtract {
            return Self(uptimeNanoseconds: magnitude < base ? base - magnitude : 1)
        }
        let (value, overflow) = base.addingReportingOverflow(magnitude)
        return overflow ? .distantFuture : Self(uptimeNanoseconds: value)
    }

    public static func + (time: DispatchTime, interval: DispatchTimeInterval) -> DispatchTime {
        guard let nanoseconds = interval.nanoseconds else { return .distantFuture }
        return time.offset(by: nanoseconds.magnitude, subtract: nanoseconds < 0)
    }

    public static func - (time: DispatchTime, interval: DispatchTimeInterval) -> DispatchTime {
        guard let nanoseconds = interval.nanoseconds else { return Self(uptimeNanoseconds: 1) }
        return time.offset(by: nanoseconds.magnitude, subtract: nanoseconds > 0)
    }

    public static func + (time: DispatchTime, seconds: Double) -> DispatchTime {
        let magnitude = (abs(seconds) * 1_000_000_000).rounded(.towardZero)
        return time.offset(by: UInt64(exactly: magnitude) ?? .max, subtract: seconds < 0)
    }

    public static func - (time: DispatchTime, seconds: Double) -> DispatchTime {
        time + (-seconds)
    }
}

public enum DispatchTimeInterval: Equatable, Sendable {
    case seconds(Int)
    case milliseconds(Int)
    case microseconds(Int)
    case nanoseconds(Int)
    case never

    fileprivate var nanoseconds: Int64? {
        // WASIp1 has 32-bit Int, so even its largest seconds count fits here.
        switch self {
        case .seconds(let value): Int64(value) * 1_000_000_000
        case .milliseconds(let value): Int64(value) * 1_000_000
        case .microseconds(let value): Int64(value) * 1_000
        case .nanoseconds(let value): Int64(value)
        case .never: nil
        }
    }
}
#endif
