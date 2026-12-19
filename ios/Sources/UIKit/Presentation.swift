#if os(WASI)
import Foundation
import PilotClawRuntime

public enum UIModalPresentationStyle: Int, Sendable {
    case automatic = -2, none = -1, fullScreen = 0, pageSheet, formSheet, currentContext
    case custom, overFullScreen, overCurrentContext, popover

    var usesSheetController: Bool { self == .pageSheet || self == .formSheet }
}

@MainActor
open class UIPresentationController {
    private weak var associatedController: UIViewController?
    private var retainedController: UIViewController?

    public var presentedViewController: UIViewController { retainedController ?? associatedController! }
    var presenter: UIViewController?
    weak var hostWindow: UIWindow?
    weak var source: UIViewController?
    var isPresenting = false
    var style: UIModalPresentationStyle
    lazy var backgroundID = Preview.allocateViewID()
    private lazy var dimmingID = Preview.allocateViewID()

    open var presentingViewController: UIViewController { presenter! }
    open var presentationStyle: UIModalPresentationStyle { style }
    open var containerView: UIView? { hostWindow }
    open var presentedView: UIView? { presentedViewController.view }
    open var frameOfPresentedViewInContainerView: CGRect {
        guard let bounds = containerView?.bounds else { return .zero }
        guard isSheet else { return bounds }
        let width = min(bounds.width * 0.92, 540)
        let height = bounds.height * 0.90
        return CGRect(x: bounds.midX - width / 2, y: bounds.maxY - height, width: width, height: height)
    }

    private var isSheet: Bool {
        switch presentationStyle {
        case .pageSheet, .formSheet, .popover: true
        default: false
        }
    }

    func surface(for content: Element) -> Element {
        switch presentationStyle {
        case .overFullScreen, .overCurrentContext: return content
        default:
            let panel = Element.background(id: backgroundID, rgba: UIColor.systemBackground.rgba, child: content)
            return isSheet ? .clip(spec: ShapeSpec(radius: 16, continuous: true), child: panel) : panel
        }
    }

    func dimmingLayer(in bounds: CGRect) -> PositionedElement? {
        guard isSheet else { return nil }
        return .init(frame: bounds, element: .fill(id: dimmingID, rgba: [0, 0, 0, 51]))
    }

    open var shouldRemovePresentersView: Bool { presentationStyle == .fullScreen }

    public init(presentedViewController: UIViewController, presenting presentingViewController: UIViewController?) {
        retainedController = presentedViewController
        presenter = presentingViewController
        style = presentedViewController.modalPresentationStyle
    }

    // A prepared sheet belongs to its controller. The active presentation takes over ownership.
    init(preparing controller: UIViewController) {
        associatedController = controller
        style = controller.modalPresentationStyle
    }

    func retainPresentedController(_ controller: UIViewController) {
        retainedController = controller
    }

    open func presentationTransitionWillBegin() {}
    open func presentationTransitionDidEnd(_ completed: Bool) {}
    open func dismissalTransitionWillBegin() {}
    open func dismissalTransitionDidEnd(_ completed: Bool) {}
}

extension UIWindow {
    func schedulePresentation(
        from source: UIViewController, of controller: UIViewController, animated: Bool, completion: (() -> Void)?
    ) {
        let presenter = presentations.last?.presentedViewController ?? rootViewController
        guard !isHidden, let presenter, source.isContained(in: presenter), presenter.outgoingPresentation == nil,
              !presenter.isContained(in: controller), controller.parent == nil,
              controller.viewIfLoaded?.window == nil, controller.incomingPresentation == nil,
              controller.outgoingPresentation == nil, let presentation = controller.presentationControllerForPresenting() else {
            return
        }
        presentation.presenter = presenter
        presentation.hostWindow = self
        presentation.isPresenting = true
        presentation.source = source
        controller.beginPresentation(using: presentation)
        presenter.outgoingPresentation = presentation
        presentationRequests.append { [weak self] in
            guard let self else { return }
            guard presentation.source?.viewIfLoaded?.window === self, presenter.viewIfLoaded?.window === self else {
                presenter.outgoingPresentation = nil
                controller.clearPresentation()
                presentation.isPresenting = false
                presentation.hostWindow = nil
                return
            }
            try showPresentation(presentation, from: presenter, animated: animated, completion: completion)
        }
    }

    private func showPresentation(
        _ presentation: UIPresentationController, from presenter: UIViewController, animated: Bool,
        completion: (() -> Void)?
    ) throws {
        let controller = presentation.presentedViewController
        presentations.append(presentation)
        presentation.presentationTransitionWillBegin()
        let removesPresenter = presentation.shouldRemovePresentersView
        if removesPresenter { presenter.beginHostedAppearance(false, animated: animated) }
        controller.beginHostedAppearance(true, animated: animated)
        if let view = presentation.presentedView {
            view.frame = presentation.frameOfPresentedViewInContainerView
            addSubview(view)
        }

        do {
            defer {
                controller.endAppearanceTransition()
                if removesPresenter {
                    presenter.viewIfLoaded?.removeFromSuperview()
                    presenter.endAppearanceTransition()
                }
                presentation.isPresenting = false
            }
            try layoutHierarchy()
        }
        presentation.presentationTransitionDidEnd(true)
        completion?()
    }

    func scheduleDismissal(of presentation: UIPresentationController, animated: Bool, completion: (() -> Void)?) {
        presentationRequests.append { [weak self, weak presentation] in
            guard let self, let presentation, let index = presentations.firstIndex(where: { $0 === presentation }) else {
                return
            }
            try dismissPresentations(from: index, animated: animated, restorePresenter: true)
            completion?()
        }
    }

    package func dismissPresentations(
        of owner: UIViewController, restorePresenter: Bool
    ) throws {
        guard let index = presentations.firstIndex(where: {
            $0.source?.isContained(in: owner) == true || $0.presenter?.isContained(in: owner) == true
        }) else { return }
        try dismissPresentations(from: index, animated: false, restorePresenter: restorePresenter)
    }

    private func dismissPresentations(from index: Int, animated: Bool, restorePresenter: Bool) throws {
        let dismissed = Array(presentations[index...].reversed())
        let first = presentations[index]
        let restored = restorePresenter && first.shouldRemovePresentersView ? first.presenter : nil
        for presentation in dismissed {
            let controller = presentation.presentedViewController
            controller.isBeingDismissed = true
            presentation.dismissalTransitionWillBegin()
            controller.beginHostedAppearance(false, animated: animated)
        }
        restored?.beginHostedAppearance(true, animated: animated)

        for presentation in dismissed {
            let controller = presentation.presentedViewController
            presentation.presentedView?.removeFromSuperview()
            presentation.presenter?.outgoingPresentation = nil
            controller.clearPresentation()
        }
        presentations.removeSubrange(index...)
        if let view = restored?.view {
            view.frame = first.presenter?.incomingPresentation?.frameOfPresentedViewInContainerView ?? bounds
            addSubview(view)
        }

        do {
            defer {
                restored?.endAppearanceTransition()
                for presentation in dismissed {
                    presentation.presentedViewController.endAppearanceTransition()
                    presentation.presentedViewController.isBeingDismissed = false
                    presentation.hostWindow = nil
                }
            }
            try layoutHierarchy()
        }
        for presentation in dismissed { presentation.dismissalTransitionDidEnd(true) }
    }

    var presentationViews: Set<ObjectIdentifier> {
        Set(presentations.compactMap { $0.presentedView.map(ObjectIdentifier.init) })
    }

    package func presentationSnapshot(
        over base: Element, controls baseControls: [UInt32: Control]
    ) throws -> (Element, [UInt32: Control]) {
        guard !presentations.isEmpty else { return (base, baseControls) }
        let size = bounds.size
        var layers: [PositionedElement] = []
        var controls: [UInt32: Control] = [:]
        if presentations.allSatisfy({ !$0.shouldRemovePresentersView }) {
            layers.append(.init(frame: bounds, element: .accessibilityHidden(child: .hitTestingDisabled(child: base))))
        }
        for (index, presentation) in presentations.enumerated() {
            guard let view = presentation.presentedView, view.window === self else { continue }
            let isTop = index == presentations.count - 1
            // The snapshot is local to the modal's frame. Place it in window coordinates below.
            let origin = CGPoint(x: -view.frame.minX, y: -view.frame.minY)
            let (content, actions) = try view.previewTree(size: view.frame.size, enabled: isTop, origin: origin)
            let element = presentation.surface(for: content)
            if let dimming = presentation.dimmingLayer(in: bounds) { layers.append(dimming) }
            layers.append(.init(frame: view.frame, element: isTop ? element : .accessibilityHidden(child: element)))
            if isTop { controls = actions }
        }
        return (.positioned(width: size.width, height: size.height, children: layers), controls)
    }
}

#endif
