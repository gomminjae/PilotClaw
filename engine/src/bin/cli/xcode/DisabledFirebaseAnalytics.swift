// Used when the preview was exported with --without-firebase-analytics.
// The preview cannot enable collection or send events through this module.
public enum Analytics {
    public static func setAnalyticsCollectionEnabled(_ enabled: Bool) {}

    public static func logEvent(_ name: String, parameters: [String: Any]?) {}
}
