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
    func dismantle()
}

@MainActor
final class PreviewUIView<Representable: UIViewRepresentable>: PreviewUIViewHost {
    private let coordinator: Representable.Coordinator
    private let view: Representable.UIViewType
    private let initialSize: CGSize
    private let window = UIWindow()

    init(_ representable: Representable) {
        let coordinator = representable.makeCoordinator()
        let view = representable.makeUIView(context: .init(coordinator: coordinator, environment: getCurrentEnvironment()))
        self.coordinator = coordinator
        self.view = view
        initialSize = view.bounds.size
        window.frame = CGRect(origin: .zero, size: Preview.viewportSize)
        view.previewHostWindow = window
    }

    func render(_ representable: Representable, id: UInt32, enabled: Bool) throws -> (Element, [UInt32: Control]) {
        let context = Representable.Context(coordinator: coordinator, environment: getCurrentEnvironment())
        representable.updateUIView(view, context: context)
        let proposed = Preview.uiViewProposal(id)
        let proposal = ProposedViewSize(width: proposed?.width.map { CGFloat($0) },
                                        height: proposed?.height.map { CGFloat($0) })
        let fitted = representable.sizeThatFits(proposal, uiView: view, context: context)
        let fallback = CGSize(width: initialSize.width > 0 ? initialSize.width : 10,
                              height: initialSize.height > 0 ? initialSize.height : 10)
        let size = fitted ?? proposal.replacingUnspecifiedDimensions(by: fallback)
        guard size.width.isFinite, size.height.isFinite, size.width >= 0, size.height >= 0 else {
            throw PreviewFailure("UIViewRepresentable returned an invalid size.")
        }
        let child: Element
        let controls: [UInt32: Control]
        if proposed != nil {
            view.frame = CGRect(origin: .zero, size: size)
            (child, controls) = try view.previewTree(size: size, enabled: enabled)
        } else {
            child = .positioned(width: size.width, height: size.height, children: [])
            controls = [:]
        }
        return (.uiView(id: id, width: size.width, height: size.height, flexible: fitted == nil, child: child), controls)
    }

    func dismantle() {
        Representable.dismantleUIView(view, coordinator: coordinator)
    }
}
#endif
