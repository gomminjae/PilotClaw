#if os(WASI)
import Foundation
import SwiftOpenUI

private struct SafeAreaInsetsKey: EnvironmentKey {
    static let defaultValue: EdgeInsets? = nil
}

extension EnvironmentValues {
    /// Explicit override for the insets reported by a preview geometry reader.
    public var safeAreaInsets: EdgeInsets {
        get { explicitSafeAreaInsets ?? EdgeInsets() }
        set { self[SafeAreaInsetsKey.self] = newValue }
    }

    var explicitSafeAreaInsets: EdgeInsets? { self[SafeAreaInsetsKey.self] }
}

@MainActor
protocol PreviewGeometryReader {
    func previewContent(in proxy: GeometryProxy) -> any View
}

extension GeometryReader: PreviewGeometryReader {
    @MainActor
    func previewContent(in proxy: GeometryProxy) -> any View { content(proxy) }
}
#endif
