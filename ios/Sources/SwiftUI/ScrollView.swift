#if os(WASI)
import PilotClawRuntime
import SwiftOpenUI
import UIKit

private struct IsScrollEnabledKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    public internal(set) var isScrollEnabled: Bool {
        get { self[IsScrollEnabledKey.self] }
        set { self[IsScrollEnabledKey.self] = newValue }
    }
}

private struct ScrollDisabledView<Content: View>: View, PreviewEnvironmentModifier {
    let content: Content
    let disabled: Bool

    var body: Never { fatalError("ScrollDisabledView is a primitive view.") }
    var environmentContent: any View { content }

    func applying(to environment: EnvironmentValues) -> EnvironmentValues {
        environment.setting(\.isScrollEnabled, to: environment.isScrollEnabled && !disabled)
    }
}

extension View {
    public func scrollDisabled(_ disabled: Bool) -> some View {
        ScrollDisabledView(content: self, disabled: disabled)
    }
}

@MainActor
final class PreviewScrollView: PreviewUIViewHost {
    let view = UIScrollView()

    init(id: UInt32) { view.previewScrollID = id }

    func mount(in parent: UIView, layout: HostedViewLayout, moves: inout [UIViewController]) -> UIView {
        if view.superview !== parent { parent.addSubview(view) }
        view.frame = layout.frame
        view.contentSize = layout.scrollContentSize ?? .zero
        let offset = view.contentOffset
        let x = min(max(0, offset.x), max(0, view.contentSize.width - view.bounds.width))
        let y = min(max(0, offset.y), max(0, view.contentSize.height - view.bounds.height))
        view.recordScrollOffset(CGPoint(x: x, y: y), revision: view.previewScrollPosition.revision,
                                programmatic: true, finished: false)
        return view
    }

    func unmount() { view.removeFromSuperview() }
    func dismantle() { unmount() }
}
#endif
