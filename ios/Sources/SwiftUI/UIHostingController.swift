#if os(WASI)
import Foundation
import PilotClawRuntime
import SwiftOpenUI
import UIKit

open class UIHostingController<Content: View>: UIViewController {
    public var rootView: Content {
        didSet {
            session.root = rootView
            viewIfLoaded?.setNeedsLayout()
        }
    }

    private let session: Session

    public init(rootView: Content) {
        self.rootView = rootView
        session = Session(root: rootView, title: "", delegate: nil)
        super.init(nibName: nil, bundle: nil)
    }

    public required init?(coder: NSCoder) { nil }

    open override func loadView() {
        view = HostingView(controller: self)
    }

    public func sizeThatFits(in size: CGSize) -> CGSize {
        (try? session.measure(size, environment: hostingEnvironment)) ?? .zero
    }

    private var hostingEnvironment: EnvironmentValues {
        var environment = getCurrentEnvironment().setting(\.dismiss, to: DismissAction { [weak self] in
            guard let self, presentingViewController != nil else { return }
            dismiss(animated: true)
        })
        environment.isPresented = presentingViewController != nil
        return environment
    }

    private final class HostingView: UIView, PreviewEmbeddedView {
        private weak var controller: UIHostingController?
        private lazy var id = Preview.allocateViewID()

        init(controller: UIHostingController) {
            self.controller = controller
            super.init(frame: .zero)
            isOpaque = false
        }

        required init() { super.init() }

        func previewContent(size: CGSize, enabled: Bool) throws -> (Element, [UInt32: Control]) {
            guard let controller else { return (.positioned(width: size.width, height: size.height, children: []), [:]) }
            let session = controller.session
            let screen = try session.screen(viewport: size, enabled: enabled, environment: controller.hostingEnvironment)
            let didPublish = screen.didPublish
            Preview.stageEmbedded(id, hasUIViews: screen.needsLayoutFeedback, animation: screen.animation,
                                  didPublish: { didPublish?($0) }, didUnmount: { session.disappear() })
            let frame = FrameSpec(horizontal: Self.fixed(size.width), vertical: Self.fixed(size.height),
                                  horizontalAlignment: "center", verticalAlignment: "center")
            return (.frame(spec: frame, child: screen.root), screen.controls)
        }

        private static func fixed(_ value: CGFloat) -> FrameDimension {
            FrameDimension(fixed: value, minimum: nil, ideal: nil, maximum: nil)
        }
    }
}
#endif
