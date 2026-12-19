#if os(WASI)
import SwiftOpenUI
import UIKit
import PilotClawRuntime

public struct ProposedViewSize: Sendable {
    public var width: CGFloat?
    public var height: CGFloat?

    public init(width: CGFloat?, height: CGFloat?) {
        self.width = width
        self.height = height
    }

    public init(_ size: CGSize) {
        self.init(width: size.width, height: size.height)
    }

    public static let unspecified = Self(width: nil, height: nil)
    public static let zero = Self(width: 0, height: 0)
    public static let infinity = Self(width: .infinity, height: .infinity)

    public func replacingUnspecifiedDimensions(by size: CGSize = CGSize(width: 10, height: 10)) -> CGSize {
        CGSize(width: width ?? size.width, height: height ?? size.height)
    }
}

@MainActor @preconcurrency
public protocol UIViewRepresentable: View where Body == Never {
    associatedtype UIViewType: UIView
    associatedtype Coordinator = Void
    typealias Context = UIViewRepresentableContext<Self>

    func makeCoordinator() -> Coordinator
    func makeUIView(context: Context) -> UIViewType
    func updateUIView(_ uiView: UIViewType, context: Context)
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIViewType, context: Context) -> CGSize?
    static func dismantleUIView(_ uiView: UIViewType, coordinator: Coordinator)
}

extension UIViewRepresentable {
    nonisolated public var body: Never { fatalError("UIViewRepresentable is a primitive view.") }
    public func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIViewType, context: Context) -> CGSize? { nil }
    public static func dismantleUIView(_ uiView: UIViewType, coordinator: Coordinator) {}
}

extension UIViewRepresentable where Coordinator == Void {
    public func makeCoordinator() {}
}

@MainActor
public struct UIViewRepresentableContext<Representable: UIViewRepresentable> {
    public let coordinator: Representable.Coordinator
    public let environment: EnvironmentValues
}

@MainActor
protocol PreviewUIViewHost: AnyObject {
    func dismantle() throws
}

@MainActor
final class PreviewUIView<Instance, Coordinator>: PreviewUIViewHost {
    private let instance: Instance
    private let coordinator: Coordinator
    private let representedView: UIView?
    private weak var mountedView: UIView?
    private var dismantled = false
    private let initialSize: CGSize
    private let window: UIWindow
    private let controller: UIViewController?
    private let onDismantle: @MainActor (Instance, Coordinator) -> Void

    private init(
        _ instance: Instance, coordinator: Coordinator, view: UIView, window: UIWindow,
        controller: UIViewController? = nil, dismantle: @escaping @MainActor (Instance, Coordinator) -> Void
    ) {
        self.instance = instance
        self.coordinator = coordinator
        representedView = controller == nil ? view : nil
        initialSize = view.bounds.size
        self.window = window
        self.controller = controller
        onDismantle = dismantle
        if controller == nil { view.previewHostWindow = window }
    }

    convenience init<R: UIViewRepresentable>(_ representable: R, window: UIWindow)
        where Instance == R.UIViewType, Coordinator == R.Coordinator
    {
        let coordinator = representable.makeCoordinator()
        let view = representable.makeUIView(context: .init(coordinator: coordinator, environment: getCurrentEnvironment()))
        self.init(view, coordinator: coordinator, view: view, window: window) {
            R.dismantleUIView($0, coordinator: $1)
        }
    }

    convenience init<R: UIViewControllerRepresentable>(_ representable: R, window: UIWindow)
        where Instance == R.UIViewControllerType, Coordinator == R.Coordinator
    {
        let coordinator = representable.makeCoordinator()
        let context = R.Context(coordinator: coordinator, environment: getCurrentEnvironment())
        let controller = representable.makeUIViewController(context: context)
        self.init(controller, coordinator: coordinator, view: controller.view, window: window, controller: controller) {
            R.dismantleUIViewController($0, coordinator: $1)
        }
    }

    func render<R: UIViewRepresentable>(
        _ representable: R, id: UInt32, enabled: Bool, measuring: Bool
    ) throws -> (Element, [UInt32: Control])
        where Instance == R.UIViewType, Coordinator == R.Coordinator
    {
        let context = R.Context(coordinator: coordinator, environment: getCurrentEnvironment())
        representable.updateUIView(instance, context: context)
        return try render(id: id, enabled: enabled, measuring: measuring, name: "UIViewRepresentable") {
            representable.sizeThatFits($0, uiView: instance, context: context)
        }
    }

    func render<R: UIViewControllerRepresentable>(
        _ representable: R, id: UInt32, enabled: Bool, measuring: Bool
    ) throws -> (Element, [UInt32: Control]) where Instance == R.UIViewControllerType, Coordinator == R.Coordinator {
        let context = R.Context(coordinator: coordinator, environment: getCurrentEnvironment())
        representable.updateUIViewController(instance, context: context)
        return try render(id: id, enabled: enabled, measuring: measuring, name: "UIViewControllerRepresentable") {
            representable.sizeThatFits($0, uiViewController: instance, context: context)
        }
    }

    private func render(
        id: UInt32, enabled: Bool, measuring: Bool, name: String,
        sizeThatFits: (ProposedViewSize) -> CGSize?
    ) throws -> (Element, [UInt32: Control]) {
        let proposed = Preview.uiViewProposal(id)
        let proposal = ProposedViewSize(width: proposed?.width.map { CGFloat($0) },
                                        height: proposed?.height.map { CGFloat($0) })
        let fitted = sizeThatFits(proposal)
        let view: UIView? = controller?.view ?? representedView
        let intrinsic = (view as? UIImageView)?.previewIntrinsicSize
        let fallback = CGSize(width: initialSize.width > 0 ? initialSize.width : (intrinsic?.width ?? 10),
                              height: initialSize.height > 0 ? initialSize.height : (intrinsic?.height ?? 10))
        let size = fitted ?? proposal.replacingUnspecifiedDimensions(by: fallback)
        guard size.width.isFinite, size.height.isFinite, size.width >= 0, size.height >= 0 else {
            throw PreviewFailure("\(name) returned an invalid size.")
        }
        let child: Element
        let controls: [UInt32: Control]
        if !measuring, proposed != nil, let view {
            view.frame = CGRect(origin: .zero, size: size)
            if let controller, let parent = window.rootViewController {
                let attaching = controller.parent !== parent
                if attaching { parent.addChild(controller) }
                if view.superview !== parent.view {
                    mountedView?.removeFromSuperview()
                    parent.view.addSubview(view)
                    mountedView = view
                }
                if attaching { controller.didMove(toParent: parent) }
            }
            if controller != nil {
                try view.layoutHierarchy()
                window.finishSubviewAppearance()
            }
            (child, controls) = try view.previewTree(size: size, enabled: enabled)
        } else {
            child = .positioned(width: size.width, height: size.height, children: [])
            controls = [:]
        }
        return (.uiView(id: id, width: size.width, height: size.height, flexible: fitted == nil, child: child), controls)
    }

    func dismantle() throws {
        guard !dismantled else { return }
        dismantled = true
        defer { onDismantle(instance, coordinator) }
        guard let controller else {
            representedView?.stopPreviewAnimations()
            representedView?.previewHostWindow = nil
            return
        }
        (mountedView ?? controller.viewIfLoaded)?.stopPreviewAnimations()
        guard controller.parent != nil else { return }
        defer {
            controller.willMove(toParent: nil)
            mountedView?.removeFromSuperview()
            controller.removeFromParent()
            window.finishSubviewAppearance()
        }
        try window.dismissPresentations(of: controller, restorePresenter: true)
    }
}
#endif
