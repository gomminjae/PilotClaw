#if os(WASI)
@_exported import Foundation
@_exported import QuartzCore
import CoreGraphics
import ObjectiveC
import PilotClawRuntime

@MainActor
open class UIResponder: ObjectAssociationOwner {
    package var objectAssociations = ObjectAssociations()

    public init() {}
}

public enum UIUserInterfaceLayoutDirection: Int, Sendable {
    case leftToRight, rightToLeft
}

public enum UISemanticContentAttribute: Int, Sendable {
    case unspecified, playback, spatial, forceLeftToRight, forceRightToLeft
}

public enum UIUserInterfaceSizeClass: Int, Sendable {
    case unspecified, compact, regular
}

public enum UIUserInterfaceStyle: Sendable {
    case unspecified, light, dark
}

public struct UITraitCollection: Equatable, Sendable {
    public let userInterfaceStyle: UIUserInterfaceStyle
    public let horizontalSizeClass: UIUserInterfaceSizeClass
    public let verticalSizeClass: UIUserInterfaceSizeClass

    public init(userInterfaceStyle: UIUserInterfaceStyle) {
        self.userInterfaceStyle = userInterfaceStyle
        horizontalSizeClass = .unspecified
        verticalSizeClass = .unspecified
    }

    init(previewSize: CGSize) {
        userInterfaceStyle = Self.current.userInterfaceStyle
        horizontalSizeClass = min(previewSize.width, previewSize.height) < 600 ? .compact : .regular
        verticalSizeClass = previewSize.height < 500 ? .compact : .regular
    }

    public static var current: Self {
        Self(userInterfaceStyle: PreviewPreferences.darkAppearance ? .dark : .light)
    }
}

public final class UIColor: Sendable {
    private enum Storage: Sendable {
        case components(SIMD4<UInt8>)
        case provider(@Sendable (UITraitCollection) -> UIColor)
    }

    private let storage: Storage

    package var rgbaComponents: SIMD4<UInt8> {
        let color = resolvedColor(with: .current)
        guard case .components(let components) = color.storage else { return .zero }
        return components
    }

    var rgba: [UInt8] {
        let components = rgbaComponents
        return [components.x, components.y, components.z, components.w]
    }

    public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        storage = .components(CGColor(red: red, green: green, blue: blue, alpha: alpha).rgbaComponents)
    }

    public convenience init() {
        self.init(components: .zero)
    }

    public init(cgColor: CGColor) {
        storage = .components(cgColor.rgbaComponents)
    }

    public var cgColor: CGColor { CGColor(rgbaComponents: rgbaComponents) }

    public convenience init?(named name: String) {
        self.init(named: name, in: nil, compatibleWith: nil)
    }

    public convenience init?(named name: String, in bundle: Bundle?, compatibleWith _: UITraitCollection?) {
        guard let color = PreviewAssets.color(named: name, in: bundle),
              let light = color.rgba(darkAppearance: false),
              let dark = color.rgba(darkAppearance: true) else { return nil }
        self.init(light: light, dark: dark)
    }

    public init(dynamicProvider: @escaping @Sendable (UITraitCollection) -> UIColor) {
        storage = .provider(dynamicProvider)
    }

    public func resolvedColor(with traits: UITraitCollection) -> UIColor {
        var color = self
        var visited: [UIColor] = []
        while case .provider(let provider) = color.storage {
            guard !visited.contains(where: { $0 === color }) else { return .clear }
            visited.append(color)
            color = provider(traits)
        }
        return color
    }

    public func withAlphaComponent(_ alpha: CGFloat) -> UIColor {
        switch storage {
        case .components(var components):
            components.w = CGColor.byte(alpha)
            return UIColor(components: components)
        case .provider:
            return UIColor { self.resolvedColor(with: $0).withAlphaComponent(alpha) }
        }
    }

    private init(components: SIMD4<UInt8>) {
        storage = .components(components)
    }

    private convenience init(light: SIMD4<UInt8>, dark: SIMD4<UInt8>) {
        self.init { UIColor(components: $0.userInterfaceStyle == .dark ? dark : light) }
    }

    public static let clear = UIColor(red: 0, green: 0, blue: 0, alpha: 0)
    public static let white = UIColor(red: 1, green: 1, blue: 1, alpha: 1)
    public static let black = UIColor(red: 0, green: 0, blue: 0, alpha: 1)
    // Standard-contrast colors resolved in UIKit on iOS 26.
    public static let systemBackground = UIColor(light: .init(255, 255, 255, 255), dark: .init(0, 0, 0, 255))
    public static let label = UIColor(light: .init(0, 0, 0, 255), dark: .init(255, 255, 255, 255))
    public static let systemRed = UIColor(light: .init(255, 56, 60, 255), dark: .init(255, 66, 69, 255))
    public static let systemGreen = UIColor(light: .init(52, 199, 89, 255), dark: .init(48, 209, 88, 255))
    public static let systemPink = UIColor(light: .init(255, 45, 85, 255), dark: .init(255, 55, 95, 255))
    public static let systemGray4 = UIColor(light: .init(209, 209, 214, 255), dark: .init(58, 58, 60, 255))
    public static let systemGroupedBackground = UIColor(
        light: .init(242, 242, 247, 255), dark: .init(0, 0, 0, 255)
    )
    public static let secondarySystemGroupedBackground = UIColor(
        light: .init(255, 255, 255, 255), dark: .init(28, 28, 30, 255)
    )
    public static let tertiarySystemGroupedBackground = UIColor(
        light: .init(242, 242, 247, 255), dark: .init(44, 44, 46, 255)
    )
}

open class UIView: UIResponder {
    open var frame: CGRect {
        didSet {
            if frame != oldValue { setNeedsLayout() }
        }
    }
    open var bounds: CGRect {
        get { CGRect(origin: boundsOrigin, size: frame.size) }
        set {
            boundsOrigin = newValue.origin
            frame.size = newValue.size
            setNeedsLayout()
        }
    }
    open var backgroundColor: UIColor?
    public enum ContentMode {
        case scaleToFill, scaleAspectFit, scaleAspectFill, redraw
        case center, top, bottom, left, right, topLeft, topRight, bottomLeft, bottomRight
    }

    open var contentMode: ContentMode = .scaleToFill
    public let layer = CALayer()
    open var clipsToBounds: Bool {
        get { layer.masksToBounds }
        set { layer.masksToBounds = newValue }
    }
    open var isHidden = false
    open var isOpaque = true
    open var isUserInteractionEnabled = true
    open var semanticContentAttribute: UISemanticContentAttribute = .unspecified {
        didSet { if semanticContentAttribute != oldValue { setNeedsLayout() } }
    }
    open var effectiveUserInterfaceLayoutDirection: UIUserInterfaceLayoutDirection {
        Self.userInterfaceLayoutDirection(for: semanticContentAttribute)
    }
    open var accessibilityLabel: String?
    open var translatesAutoresizingMaskIntoConstraints = true {
        didSet { if oldValue != translatesAutoresizingMaskIntoConstraints { setNeedsLayout() } }
    }
    public private(set) lazy var safeAreaLayoutGuide = UILayoutGuide(owningView: self)
    public internal(set) var constraints: [NSLayoutConstraint] = []
    public private(set) weak var superview: UIView?
    weak var owningViewController: UIViewController?
    open var window: UIWindow? { (self as? UIWindow) ?? superview?.window }
    public private(set) var subviews: [UIView] = []
    var previewGestureRecognizers: [UIGestureRecognizer] = []
    private var installedInteractions: [any UIInteraction] = []
    open var interactions: [any UIInteraction] {
        get { installedInteractions }
        set {
            for interaction in installedInteractions where !newValue.contains(where: { $0 === interaction }) {
                removeInteraction(interaction)
            }
            for interaction in newValue { addInteraction(interaction) }
        }
    }

    open func addInteraction(_ interaction: any UIInteraction) {
        guard !installedInteractions.contains(where: { $0 === interaction }) else { return }
        interaction.view?.removeInteraction(interaction)
        interaction.willMove(to: self)
        installedInteractions.append(interaction)
        interaction.didMove(to: self)
        setNeedsLayout()
    }

    open func removeInteraction(_ interaction: any UIInteraction) {
        guard let index = installedInteractions.firstIndex(where: { $0 === interaction }) else { return }
        installedInteractions.remove(at: index)
        interaction.willMove(to: nil)
        interaction.didMove(to: nil)
        setNeedsLayout()
    }
    private var boundsOrigin = CGPoint.zero
    private(set) var needsLayout = true
    private var isPerformingLayout = false
    private(set) var layoutHugging: [UILayoutPriority] = [.defaultLow, .defaultLow]
    private(set) var layoutCompression: [UILayoutPriority] = [.defaultHigh, .defaultHigh]
    var previewContentID: UInt32?
    var previewBackgroundID: UInt32?
    var previewBorderID: UInt32?
    var previewListTransitionID: UInt32?
    var previewIsMoving = false
    var previewSwipeIDs: ListSwipeIDs?

    func resetPreviewListIdentity() {
        previewListTransitionID = nil
        previewIsMoving = false
        previewSwipeIDs = nil
        previewContentID = nil
        previewBackgroundID = nil
        previewBorderID = nil
        for child in subviews { child.resetPreviewListIdentity() }
    }

    func orderListCells(_ cells: [UIView]) {
        let identities = Set(cells.map(ObjectIdentifier.init))
        var ordered = cells.makeIterator()
        for index in subviews.indices where identities.contains(ObjectIdentifier(subviews[index])) {
            if let cell = ordered.next() { subviews[index] = cell }
        }
    }

    public required override init() {
        frame = .zero
        super.init()
    }

    public init(frame: CGRect) {
        self.frame = frame
        super.init()
    }

    open class func userInterfaceLayoutDirection(
        for attribute: UISemanticContentAttribute
    ) -> UIUserInterfaceLayoutDirection {
        userInterfaceLayoutDirection(for: attribute, relativeTo: .leftToRight)
    }

    open class func userInterfaceLayoutDirection(
        for attribute: UISemanticContentAttribute, relativeTo layoutDirection: UIUserInterfaceLayoutDirection
    ) -> UIUserInterfaceLayoutDirection {
        switch attribute {
        case .unspecified: layoutDirection
        case .playback, .spatial, .forceLeftToRight: .leftToRight
        case .forceRightToLeft: .rightToLeft
        }
    }

    open func addGestureRecognizer(_ gestureRecognizer: UIGestureRecognizer) {
        guard gestureRecognizer.view !== self else { return }
        gestureRecognizer.view?.removeGestureRecognizer(gestureRecognizer)
        previewGestureRecognizers.append(gestureRecognizer)
        gestureRecognizer.view = self
    }

    open func removeGestureRecognizer(_ gestureRecognizer: UIGestureRecognizer) {
        guard gestureRecognizer.view === self else { return }
        previewGestureRecognizers.removeAll { $0 === gestureRecognizer }
        gestureRecognizer.view = nil
    }

    open var gestureRecognizers: [UIGestureRecognizer]? {
        get { previewGestureRecognizers.isEmpty ? nil : previewGestureRecognizers }
        set {
            previewGestureRecognizers.forEach { removeGestureRecognizer($0) }
            newValue?.forEach { addGestureRecognizer($0) }
        }
    }

    open func addSubview(_ view: UIView) {
        var ancestor: UIView? = self
        while let current = ancestor {
            guard current !== view else { return }
            ancestor = current.superview
        }
        if view.superview === self {
            subviews.removeAll { $0 === view }
        } else {
            let destination = window
            if view.window !== destination {
                view.removeFromSuperview()
            } else {
                if let old = view.superview {
                    destination?.beginSubviewAppearance(view, under: old, appearing: false, excluding: self)
                }
                view.detachFromSuperview()
            }
            destination?.beginSubviewAppearance(view, under: self, appearing: true)
            view.superview = self
        }
        subviews.append(view)
        setNeedsLayout()
    }

    open func bringSubviewToFront(_ view: UIView) {
        guard view.superview === self, subviews.last !== view else { return }
        subviews.removeAll { $0 === view }
        subviews.append(view)
        setNeedsLayout()
    }

    open func sendSubviewToBack(_ view: UIView) {
        guard view.superview === self, subviews.first !== view else { return }
        subviews.removeAll { $0 === view }
        subviews.insert(view, at: 0)
        setNeedsLayout()
    }

    open func removeFromSuperview() {
        guard let superview else { return }
        window?.beginSubviewAppearance(self, under: superview, appearing: false)
        detachFromSuperview()
    }

    private func detachFromSuperview() {
        guard let superview else { return }
        var ancestor: UIView? = superview
        while let owner = ancestor {
            NSLayoutConstraint.deactivate(owner.constraints.filter { $0.references(self) })
            ancestor = owner.superview
        }
        (superview as? UIStackView)?.removeArrangedSubview(self)
        superview.subviews.removeAll { $0 === self }
        self.superview = nil
        stopPreviewAnimations()
        superview.setNeedsLayout()
    }

    package func stopPreviewAnimations() {
        (self as? UIImageView)?.stopAnimating()
        for subview in subviews { subview.stopPreviewAnimations() }
    }

    func isInside(_ view: UIView) -> Bool {
        self === view || superview?.isInside(view) == true
    }

    open func isDescendant(of view: UIView) -> Bool {
        self === view || superview?.isDescendant(of: view) == true
    }

    func containedControllers() -> [UIViewController] {
        if let owningViewController { return [owningViewController] }
        return subviews.flatMap { $0.containedControllers() }
    }

    open func setNeedsLayout() {
        needsLayout = true
        superview?.setNeedsLayout()
    }

    open func layoutIfNeeded() {
        var root = self
        while let parent = root.superview { root = parent }
        // A failed provisional layout stays pending so the preview can report it after the window is mounted.
        try? root.layoutHierarchy()
    }

    var remeasuresPreviewContent: Bool { false }

    func invalidatePreviewMeasurements() {
        if remeasuresPreviewContent { setNeedsLayout() }
        for subview in subviews { subview.invalidatePreviewMeasurements() }
    }

    package func layoutHierarchy() throws {
        guard needsLayout, !isPerformingLayout else { return }
        isPerformingLayout = true
        defer { isPerformingLayout = false }
        var layout = AutoLayout()
        try layout.apply(to: self)
        layoutDescendants()
    }

    private func layoutDescendants() {
        if needsLayout {
            needsLayout = false
            owningViewController?.viewWillLayoutSubviews()
            layoutSubviews()
            owningViewController?.viewDidLayoutSubviews()
        }
        for subview in subviews { subview.layoutDescendants() }
    }

    open func layoutSubviews() {}

    open func sizeThatFits(_ size: CGSize) -> CGSize { bounds.size }

    open func systemLayoutSizeFitting(_ targetSize: CGSize) -> CGSize {
        systemLayoutSizeFitting(targetSize, withHorizontalFittingPriority: .fittingSizeLevel,
                                verticalFittingPriority: .fittingSizeLevel)
    }

    open func systemLayoutSizeFitting(_ targetSize: CGSize, withHorizontalFittingPriority horizontal: UILayoutPriority,
                                      verticalFittingPriority vertical: UILayoutPriority) -> CGSize {
        var layout = AutoLayout()
        return (try? layout.fittingSize(of: self, target: targetSize, horizontal: horizontal, vertical: vertical))
            ?? .zero
    }

    open func setContentHuggingPriority(_ priority: UILayoutPriority, for axis: NSLayoutConstraint.Axis) {
        layoutHugging[axis.rawValue] = priority
        setNeedsLayout()
    }

    open func contentHuggingPriority(for axis: NSLayoutConstraint.Axis) -> UILayoutPriority {
        layoutHugging[axis.rawValue]
    }

    open func setContentCompressionResistancePriority(_ priority: UILayoutPriority, for axis: NSLayoutConstraint.Axis) {
        layoutCompression[axis.rawValue] = priority
        setNeedsLayout()
    }

    open func contentCompressionResistancePriority(for axis: NSLayoutConstraint.Axis) -> UILayoutPriority {
        layoutCompression[axis.rawValue]
    }
}

@MainActor
public protocol UIScrollViewDelegate: AnyObject {
    func scrollViewDidScroll(_ scrollView: UIScrollView)
}

extension UIScrollViewDelegate {
    public func scrollViewDidScroll(_ scrollView: UIScrollView) {}
}

open class UIScrollView: UIView {
    open weak var delegate: (any UIScrollViewDelegate)?
    open var refreshControl: UIRefreshControl? {
        didSet {
            guard oldValue !== refreshControl else { return }
            if let oldValue, oldValue.superview === self {
                oldValue.previewPull.reset()
                oldValue.removeFromSuperview()
            }
            if let refreshControl {
                if let previous = refreshControl.superview as? UIScrollView, previous.refreshControl === refreshControl {
                    previous.refreshControl = nil
                }
                addSubview(refreshControl)
            }
        }
    }

    var visibleRefreshControl: UIRefreshControl? {
        guard let refreshControl, refreshControl.superview === self, !refreshControl.isHidden else { return nil }
        return refreshControl
    }

    private var userScrollEnabled = true
    package var previewAllowsScrolling = true
    open var isScrollEnabled: Bool {
        get { userScrollEnabled && previewAllowsScrolling }
        set { userScrollEnabled = newValue }
    }
    open var contentSize: CGSize = .zero {
        didSet { if contentSize != oldValue { setNeedsLayout() } }
    }
    open override var bounds: CGRect {
        get { super.bounds }
        set {
            guard newValue.origin.x.isFinite, newValue.origin.y.isFinite else { return }
            if newValue.origin != super.bounds.origin {
                advanceScrollRevision()
            }
            updateScrollBounds(newValue)
        }
    }
    open var contentOffset: CGPoint {
        get { bounds.origin }
        set { requestScrollOffset(newValue, animated: false) }
    }
    var updatesPreviewOnScroll: Bool { false }
    var previewScrollSnapInterval: CGFloat? { nil }
    package var previewScrollID: UInt32?
    private let documentBacked: Bool
    private var scrollRevision: UInt32 = 0
    private var requestedOffset: CGPoint?
    private var animatesScroll = false

    package var previewScrollPosition: ScrollPosition {
        ScrollPosition(revision: scrollRevision, offset: requestedOffset ?? contentOffset, animated: animatesScroll,
                       snapInterval: previewScrollSnapInterval.map { Double($0) })
    }

    public required init() {
        documentBacked = false
        super.init()
        clipsToBounds = true
    }

    public override init(frame: CGRect) {
        documentBacked = false
        super.init(frame: frame)
        clipsToBounds = true
    }

    package init(documentBacked: Bool) {
        self.documentBacked = documentBacked
        super.init()
        clipsToBounds = true
    }

    open func setContentOffset(_ contentOffset: CGPoint, animated: Bool) {
        if animated {
            requestScrollOffset(contentOffset, animated: true)
        } else {
            self.contentOffset = contentOffset
        }
    }

    private func requestScrollOffset(_ offset: CGPoint, animated: Bool) {
        guard offset.x.isFinite, offset.y.isFinite,
              offset != (requestedOffset ?? contentOffset) || (animatesScroll && !animated) else { return }
        if documentBacked || (animated && isScrollEnabled && previewScrollID != nil) {
            // The browser resolves document bounds and reports each effective animation position.
            advanceScrollRevision()
            requestedOffset = offset
            animatesScroll = animated
        } else {
            if requestedOffset != nil && offset == contentOffset { advanceScrollRevision() }
            bounds.origin = offset
        }
    }

    private func advanceScrollRevision() {
        scrollRevision &+= 1
        requestedOffset = nil
        animatesScroll = false
    }

    package func resetPreviewScrollOffset() {
        advanceScrollRevision()
        updateScrollBounds(CGRect(origin: .zero, size: super.bounds.size))
    }

    @discardableResult
    package func recordScrollOffset(_ offset: CGPoint, revision: UInt32,
                                    programmatic: Bool = false, finished: Bool = true) -> Bool {
        guard revision == scrollRevision, (isScrollEnabled || programmatic),
              offset.x.isFinite, offset.y.isFinite else { return false }
        let resolvedRequest = finished && requestedOffset != nil
        if resolvedRequest {
            requestedOffset = nil
            animatesScroll = false
        }
        let previous = contentOffset
        let notified = updateScrollBounds(CGRect(origin: offset, size: super.bounds.size))
        return notified || resolvedRequest || (updatesPreviewOnScroll && previous != contentOffset)
    }

    @discardableResult
    private func updateScrollBounds(_ bounds: CGRect) -> Bool {
        let previous = super.bounds
        guard bounds != previous else { return false }
        super.bounds = bounds
        guard previous.origin != bounds.origin, let delegate else { return false }
        delegate.scrollViewDidScroll(self)
        return true
    }
}

open class UILabel: UIView {
    open var text: String? { didSet { if oldValue != text { setNeedsLayout() } } }
    open var textColor: UIColor = .label
    open var numberOfLines = 1 {
        didSet { if oldValue != numberOfLines { setNeedsLayout() } }
    }

    var previewTextLayout: TextLayoutSpec? {
        numberOfLines == 1 ? nil : TextLayoutSpec(lineLimit: numberOfLines > 0 ? numberOfLines : nil)
    }

    open override func sizeThatFits(_ size: CGSize) -> CGSize {
        guard let text, !text.isEmpty else { return .zero }
        return (try? PreviewLayout.measure(.text(id: 0, label: text, font: previewFont, layout: previewTextLayout),
                                           in: size)) ?? .zero
    }

    private var assignedFont: UIFont?
    open var font: UIFont! {
        get { assignedFont ?? .systemFont(ofSize: 17) }
        set {
            assignedFont = newValue
            setNeedsLayout()
        }
    }

    var previewFont: FontSpec? {
        guard let font = assignedFont, Float(font.pointSize).isFinite, font.pointSize > 0 else { return nil }
        return FontSpec(size: font.pointSize, name: nil, weight: font.previewWeight)
    }
}

open class UIControl: UIView {
    public struct Event: OptionSet, Sendable {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }

        public static let touchUpInside = Event(rawValue: 1 << 6)
        public static let valueChanged = Event(rawValue: 1 << 12)
        public static let primaryActionTriggered = Event(rawValue: 1 << 13)
        public static let editingChanged = Event(rawValue: 1 << 17)
    }

    public struct State: OptionSet, Sendable {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }

        public static let normal: State = []
        public static let highlighted = State(rawValue: 1 << 0)
        public static let disabled = State(rawValue: 1 << 1)
    }

    open var isEnabled = true { didSet { if oldValue != isEnabled { setNeedsLayout() } } }
    open var isHighlighted = false
    open var state: State {
        var state = State.normal
        if isHighlighted { state.insert(.highlighted) }
        if !isEnabled { state.insert(.disabled) }
        return state
    }
    private var actions: [(action: UIAction, events: Event)] = []

    open func addAction(_ action: UIAction, for controlEvents: Event) {
        if let index = actions.firstIndex(where: { $0.action === action }) {
            actions[index].events.formUnion(controlEvents)
        } else {
            actions.append((action, controlEvents))
        }
    }

    open func sendActions(for controlEvents: Event) {
        for entry in actions where !entry.events.isDisjoint(with: controlEvents) {
            entry.action.perform(sender: self)
        }
    }
}

@MainActor
public final class UIAction {
    public var title: String
    public private(set) weak var sender: AnyObject?
    private let handler: (UIAction) -> Void

    public init(title: String = "", handler: @escaping (UIAction) -> Void) {
        self.title = title
        self.handler = handler
    }

    func perform(sender: AnyObject) {
        let previous = self.sender
        self.sender = sender
        defer { self.sender = previous }
        handler(self)
    }
}

open class UIButton: UIControl {
    public enum ButtonType { case custom, system }

    private var titles: [UInt: String] = [:]
    open var currentTitle: String? {
        if !isEnabled, let disabledTitle = title(for: .disabled) { return disabledTitle }
        return title(for: .normal)
    }

    public convenience init(type buttonType: ButtonType) { self.init() }

    open func setTitle(_ title: String?, for state: State) {
        guard title != titles[state.rawValue] else { return }
        titles[state.rawValue] = title
        setNeedsLayout()
    }
    open func title(for state: State) -> String? { titles[state.rawValue] }
}

open class UISwitch: UIControl {
    open var isOn = false
}

open class UITextField: UIControl {
    open var text: String?
    open var placeholder: String? { didSet { if oldValue != placeholder { setNeedsLayout() } } }
}
#endif
