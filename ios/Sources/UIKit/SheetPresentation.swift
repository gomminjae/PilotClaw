#if os(WASI)
import Foundation

@MainActor
public protocol UISheetPresentationControllerDetentResolutionContext {
    var containerTraitCollection: UITraitCollection { get }
    var maximumDetentValue: CGFloat { get }
}

open class UISheetPresentationController: UIPresentationController {
    @MainActor
    public final class Detent {
        public struct Identifier: RawRepresentable, Hashable, Sendable {
            public let rawValue: String

            public init(rawValue: String) { self.rawValue = rawValue }
            public init(_ rawValue: String) { self.init(rawValue: rawValue) }

            public static let medium = Self("com.apple.UIKit.medium")
            public static let large = Self("com.apple.UIKit.large")
        }

        public let identifier: Identifier
        private let resolver: (any UISheetPresentationControllerDetentResolutionContext) -> CGFloat?

        private init(
            identifier: Identifier,
            resolver: @escaping (any UISheetPresentationControllerDetentResolutionContext) -> CGFloat?
        ) {
            self.identifier = identifier
            self.resolver = resolver
        }

        public static func medium() -> Detent {
            Detent(identifier: .medium) { context in
                guard context.containerTraitCollection.verticalSizeClass != .compact else { return nil }
                return 0.56 * context.maximumDetentValue
            }
        }

        public static func large() -> Detent {
            Detent(identifier: .large) { $0.maximumDetentValue }
        }

        public static func custom(
            identifier: Identifier? = nil,
            resolver: @escaping (any UISheetPresentationControllerDetentResolutionContext) -> CGFloat?
        ) -> Detent {
            Detent(identifier: identifier ?? Identifier(UUID().uuidString), resolver: resolver)
        }

        public func resolvedValue(in context: any UISheetPresentationControllerDetentResolutionContext) -> CGFloat? {
            resolver(context)
        }
    }

    open var detents: [Detent] = [.large()] {
        didSet { invalidateDetents() }
    }

    open var selectedDetentIdentifier: Detent.Identifier? {
        didSet { requestLayout() }
    }

    open var prefersPageSizing: Bool {
        get { pageSizingOverride ?? (presentationStyle == .pageSheet) }
        set {
            pageSizingOverride = newValue
            requestLayout()
        }
    }

    private var pageSizingOverride: Bool?
    private var resolution: (context: ResolutionContext, detents: [ResolvedDetent])?

    private struct ResolutionContext: UISheetPresentationControllerDetentResolutionContext, Equatable {
        let containerTraitCollection: UITraitCollection
        let maximumDetentValue: CGFloat
    }

    private struct ResolvedDetent {
        let identifier: Detent.Identifier
        let height: CGFloat
    }

    open func invalidateDetents() {
        resolution = nil
        requestLayout()
    }

    open func animateChanges(_ changes: () -> Void) {
        changes()
        hostWindow?.layoutSheetChanges(self)
    }

    private func requestLayout() {
        if hostWindow != nil { presentedViewController.viewIfLoaded?.setNeedsLayout() }
    }

    open override var frameOfPresentedViewInContainerView: CGRect {
        guard let bounds = containerView?.bounds else { return .zero }
        let traits = UITraitCollection(previewSize: bounds.size)
        // The preview has no device safe-area insets. Leave a small clearance above a large sheet.
        let compactHeight = traits.verticalSizeClass == .compact
        let maximum = max(0, bounds.height - (compactHeight ? 0 : 12))
        let context = ResolutionContext(containerTraitCollection: traits, maximumDetentValue: maximum)
        let values = resolveDetents(in: context)
        guard !compactHeight else { return bounds }
        let selected = values.first { $0.identifier == selectedDetentIdentifier }
        let height = selected?.height ?? values.min(by: { $0.height < $1.height })?.height ?? maximum
        let width = sheetWidth(in: bounds, traits: traits)
        return CGRect(x: bounds.midX - width / 2, y: bounds.maxY - height, width: width, height: height)
    }

    private func resolveDetents(in context: ResolutionContext) -> [ResolvedDetent] {
        if let resolution, resolution.context == context { return resolution.detents }
        let values = detents.compactMap { detent -> ResolvedDetent? in
            guard let height = detent.resolvedValue(in: context), height.isFinite, height > 0 else { return nil }
            return ResolvedDetent(identifier: detent.identifier, height: min(height, context.maximumDetentValue))
        }
        resolution = (context, values)
        return values
    }

    private func sheetWidth(in bounds: CGRect, traits: UITraitCollection) -> CGFloat {
        guard traits.horizontalSizeClass == .regular else { return bounds.width }
        let preferred = presentedViewController.preferredContentSize.width
        let formWidth = preferred.isFinite && preferred > 0 ? preferred : 540
        return min(bounds.width - 24, prefersPageSizing ? 640 : formWidth)
    }
}

extension UIWindow {
    func layoutSheetChanges(_ sheet: UISheetPresentationController) {
        guard let view = sheet.presentedViewController.viewIfLoaded, view.superview === self else { return }
        view.frame = sheet.frameOfPresentedViewInContainerView
        layoutIfNeeded()
    }
}
#endif
