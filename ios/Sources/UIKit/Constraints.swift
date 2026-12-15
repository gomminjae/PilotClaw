#if os(WASI)
import Foundation

public struct UILayoutPriority: RawRepresentable, Comparable, Sendable {
    public let rawValue: Float

    public init(rawValue: Float) { self.rawValue = rawValue }
    public init(_ rawValue: Float) { self.init(rawValue: rawValue) }

    public static let required = UILayoutPriority(1000)
    public static let defaultHigh = UILayoutPriority(750)
    public static let defaultLow = UILayoutPriority(250)
    public static let fittingSizeLevel = UILayoutPriority(50)

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

enum LayoutAttribute: String, Encodable {
    case leading, trailing, top, bottom, centerX, centerY, width, height
}

struct AnchorItem {
    weak var view: UIView?
    let attribute: LayoutAttribute
}

@MainActor
public class NSLayoutAnchor<AnchorType> {
    fileprivate let item: AnchorItem

    fileprivate init(_ view: UIView?, _ attribute: LayoutAttribute) {
        item = AnchorItem(view: view, attribute: attribute)
    }

    public func constraint(equalTo anchor: NSLayoutAnchor<AnchorType>, constant: CGFloat = 0) -> NSLayoutConstraint {
        NSLayoutConstraint(item, .equal, anchor.item, 1, constant)
    }

    public func constraint(greaterThanOrEqualTo anchor: NSLayoutAnchor<AnchorType>, constant: CGFloat = 0) -> NSLayoutConstraint {
        NSLayoutConstraint(item, .atLeast, anchor.item, 1, constant)
    }

    public func constraint(lessThanOrEqualTo anchor: NSLayoutAnchor<AnchorType>, constant: CGFloat = 0) -> NSLayoutConstraint {
        NSLayoutConstraint(item, .atMost, anchor.item, 1, constant)
    }
}

public final class NSLayoutXAxisAnchor: NSLayoutAnchor<NSLayoutXAxisAnchor> {}
public final class NSLayoutYAxisAnchor: NSLayoutAnchor<NSLayoutYAxisAnchor> {}

public final class NSLayoutDimension: NSLayoutAnchor<NSLayoutDimension> {
    public func constraint(equalToConstant constant: CGFloat) -> NSLayoutConstraint {
        NSLayoutConstraint(item, .equal, nil, 1, constant)
    }

    public func constraint(greaterThanOrEqualToConstant constant: CGFloat) -> NSLayoutConstraint {
        NSLayoutConstraint(item, .atLeast, nil, 1, constant)
    }

    public func constraint(lessThanOrEqualToConstant constant: CGFloat) -> NSLayoutConstraint {
        NSLayoutConstraint(item, .atMost, nil, 1, constant)
    }

    public func constraint(equalTo anchor: NSLayoutDimension, multiplier: CGFloat, constant: CGFloat = 0) -> NSLayoutConstraint {
        NSLayoutConstraint(item, .equal, anchor.item, multiplier, constant)
    }

    public func constraint(greaterThanOrEqualTo anchor: NSLayoutDimension, multiplier: CGFloat, constant: CGFloat = 0) -> NSLayoutConstraint {
        NSLayoutConstraint(item, .atLeast, anchor.item, multiplier, constant)
    }

    public func constraint(lessThanOrEqualTo anchor: NSLayoutDimension, multiplier: CGFloat, constant: CGFloat = 0) -> NSLayoutConstraint {
        NSLayoutConstraint(item, .atMost, anchor.item, multiplier, constant)
    }
}

@MainActor
public final class NSLayoutConstraint {
    public enum Axis: Int, Sendable { case horizontal, vertical }
    enum Relation: String, Encodable { case equal, atLeast, atMost }

    let first: AnchorItem
    let second: AnchorItem?
    let relation: Relation
    private weak var installedOn: UIView?

    public let multiplier: CGFloat
    public var constant: CGFloat { didSet { installedOn?.setNeedsLayout() } }
    public var priority: UILayoutPriority = .required { didSet { installedOn?.setNeedsLayout() } }
    public var identifier: String?

    fileprivate init(_ first: AnchorItem, _ relation: Relation, _ second: AnchorItem?, _ multiplier: CGFloat, _ constant: CGFloat) {
        self.first = first
        self.second = second
        self.relation = relation
        self.multiplier = multiplier
        self.constant = constant
    }

    public var isActive: Bool {
        get { installedOn != nil }
        set {
            guard newValue != isActive else { return }
            if newValue, let firstView = first.view {
                let owner = commonAncestor(firstView, second?.view) ?? firstView
                owner.constraints.append(self)
                installedOn = owner
                owner.setNeedsLayout()
            } else if let owner = installedOn {
                owner.constraints.removeAll { $0 === self }
                installedOn = nil
                owner.setNeedsLayout()
            }
        }
    }

    public static func activate(_ constraints: [NSLayoutConstraint]) {
        for constraint in constraints { constraint.isActive = true }
    }

    public static func deactivate(_ constraints: [NSLayoutConstraint]) {
        for constraint in constraints { constraint.isActive = false }
    }

    func references(_ subtree: UIView) -> Bool {
        [first.view, second?.view].contains { item in
            var candidate = item
            while let view = candidate {
                if view === subtree { return true }
                candidate = view.superview
            }
            return false
        }
    }

    private func commonAncestor(_ first: UIView, _ second: UIView?) -> UIView? {
        guard let second else { return first }
        var ancestors = Set<ObjectIdentifier>()
        var candidate: UIView? = first
        while let view = candidate {
            ancestors.insert(ObjectIdentifier(view))
            candidate = view.superview
        }
        candidate = second
        while let view = candidate {
            if ancestors.contains(ObjectIdentifier(view)) { return view }
            candidate = view.superview
        }
        return nil
    }
}

@MainActor
public final class UILayoutGuide {
    public private(set) weak var owningView: UIView?

    init(owningView: UIView) { self.owningView = owningView }

    public var layoutFrame: CGRect { owningView?.bounds ?? .zero }
    public var leadingAnchor: NSLayoutXAxisAnchor { NSLayoutXAxisAnchor(owningView, .leading) }
    public var trailingAnchor: NSLayoutXAxisAnchor { NSLayoutXAxisAnchor(owningView, .trailing) }
    public var leftAnchor: NSLayoutXAxisAnchor { leadingAnchor }
    public var rightAnchor: NSLayoutXAxisAnchor { trailingAnchor }
    public var topAnchor: NSLayoutYAxisAnchor { NSLayoutYAxisAnchor(owningView, .top) }
    public var bottomAnchor: NSLayoutYAxisAnchor { NSLayoutYAxisAnchor(owningView, .bottom) }
    public var centerXAnchor: NSLayoutXAxisAnchor { NSLayoutXAxisAnchor(owningView, .centerX) }
    public var centerYAnchor: NSLayoutYAxisAnchor { NSLayoutYAxisAnchor(owningView, .centerY) }
    public var widthAnchor: NSLayoutDimension { NSLayoutDimension(owningView, .width) }
    public var heightAnchor: NSLayoutDimension { NSLayoutDimension(owningView, .height) }
}

extension UIView {
    public var leadingAnchor: NSLayoutXAxisAnchor { NSLayoutXAxisAnchor(self, .leading) }
    public var trailingAnchor: NSLayoutXAxisAnchor { NSLayoutXAxisAnchor(self, .trailing) }
    public var leftAnchor: NSLayoutXAxisAnchor { leadingAnchor }
    public var rightAnchor: NSLayoutXAxisAnchor { trailingAnchor }
    public var topAnchor: NSLayoutYAxisAnchor { NSLayoutYAxisAnchor(self, .top) }
    public var bottomAnchor: NSLayoutYAxisAnchor { NSLayoutYAxisAnchor(self, .bottom) }
    public var centerXAnchor: NSLayoutXAxisAnchor { NSLayoutXAxisAnchor(self, .centerX) }
    public var centerYAnchor: NSLayoutYAxisAnchor { NSLayoutYAxisAnchor(self, .centerY) }
    public var widthAnchor: NSLayoutDimension { NSLayoutDimension(self, .width) }
    public var heightAnchor: NSLayoutDimension { NSLayoutDimension(self, .height) }
}
#endif
