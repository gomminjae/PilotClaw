#if os(WASI)
import Foundation
import SwiftOpenUI
import PilotClawRuntime

public struct OpenURLAction: Sendable {
    public func callAsFunction(_ url: URL) {
        Preview.openURL(url)
    }
}

private struct PreviewOpenURLKey: EnvironmentKey {
    static let defaultValue = OpenURLAction()
}

extension EnvironmentValues {
    public var openURL: OpenURLAction { self[PreviewOpenURLKey.self] }
}
#endif
