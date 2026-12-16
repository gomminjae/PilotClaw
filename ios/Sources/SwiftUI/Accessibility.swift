#if os(WASI)
import PilotClawRuntime
import SwiftOpenUI

extension EnvironmentValues {
    public var accessibilityReduceMotion: Bool { PreviewPreferences.reduceMotion }
}

extension View {
    public func accessibilityHidden(_ hidden: Bool) -> some View {
        AccessibilityHiddenView(content: self, hidden: hidden)
    }
}

protocol PreviewAccessibilityLabel {
    var labeledContent: any View { get }
    var accessibilityName: String { get }
}

extension AccessibilityLabelView: PreviewAccessibilityLabel {
    var labeledContent: any View { content }
    var accessibilityName: String { label }
}

protocol PreviewAccessibilityHidden {
    var accessibilityContent: any View { get }
    var accessibilityIsHidden: Bool { get }
}

private struct AccessibilityHiddenView<Content: View>: View, PreviewAccessibilityHidden {
    let content: Content
    let hidden: Bool

    var accessibilityContent: any View { content }
    var accessibilityIsHidden: Bool { hidden }
    var body: Never { fatalError("AccessibilityHiddenView is a primitive view") }
}
#endif
