#if os(WASI)
import Foundation
import SwiftOpenUI

private struct SafeAreaInsetsKey: EnvironmentKey {
    static let defaultValue = EdgeInsets()
}

extension EnvironmentValues {
    /// Insets supplied by a preview container in the reader's environment.
    public var safeAreaInsets: EdgeInsets {
        get { self[SafeAreaInsetsKey.self] }
        set { self[SafeAreaInsetsKey.self] = newValue }
    }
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
