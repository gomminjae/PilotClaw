// The browser preview has crash reporting disabled.
public final class Crashlytics: Sendable {
    private static let shared = Crashlytics()

    private init() {}

    public static func crashlytics() -> Crashlytics { shared }

    public func setCustomValue(_ value: Any?, forKey key: String) {}

    public func record(error: any Error) {}
}
