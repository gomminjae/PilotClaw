#if os(WASI)
import Foundation
import PilotClawRuntime

@MainActor
public protocol UIApplicationDelegate: AnyObject {
    init()
    func application(
        _ application: UIApplication,
        willFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration
}

extension UIApplicationDelegate {
    public static func main() {
        Preview.open { viewport in
            try UIApplication.shared.screen(launching: Self.self, viewport: viewport)
        }
    }

    public func application(
        _ application: UIApplication,
        willFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        true
    }

    public func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        true
    }

    public func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
    }
}

@MainActor
public protocol UIWindowSceneDelegate: AnyObject {
    init()
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions)
}

open class UIScene: UIResponder {
    public struct ConnectionOptions {}
}

public final class UIWindowScene: UIScene {
    fileprivate var viewport = CGSize.zero
}

public final class UISceneSession {
    public enum Role { case windowApplication }
    public let role: Role = .windowApplication
}

@MainActor
public final class UISceneConfiguration {
    public let name: String?
    public let role: UISceneSession.Role
    public var delegateClass: AnyClass?

    public init(name: String?, sessionRole: UISceneSession.Role) {
        self.name = name
        role = sessionRole
    }
}

open class UIWindow: UIView {
    open var rootViewController: UIViewController? {
        didSet {
            if oldValue?.previewRootWindow === self { oldValue?.previewRootWindow = nil }
            rootViewController?.previewRootWindow = self
        }
    }

    open var windowScene: UIWindowScene?
    private(set) var hostedController: UIViewController?
    private weak var hostedView: UIView?
    private var pendingAppearance: [UIViewController] = []
    private lazy var previewPageID = Preview.allocateViewID()
    var presentations: [UIPresentationController] = []
    var presentationRequests: [() throws -> Void] = []

    public required init() {
        super.init()
        isHidden = true
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
    }

    public convenience init(windowScene: UIWindowScene) {
        self.init(frame: CGRect(origin: .zero, size: windowScene.viewport))
        self.windowScene = windowScene
    }

    open func makeKeyAndVisible() {
        isHidden = false
        UIApplication.shared.keyWindow = self
    }

    package func prepareRootController() throws {
        let next = isHidden ? nil : rootViewController
        if hostedController !== next { try unhostRootController() }
        hostedController = next
        guard let next, !presentations.contains(where: { $0.presenter === next && $0.shouldRemovePresentersView }) else {
            return
        }
        let view: UIView = next.view
        view.frame = bounds
        if hostedView !== view || view.superview !== self {
            hostedView?.removeFromSuperview()
            next.beginHostedAppearance(true)
            addSubview(view)
            hostedView = view
            pendingAppearance.append(next)
        }
    }

    fileprivate func unhostRootController() throws {
        guard let previous = hostedController else { return }
        try dismissPresentations(of: previous, restorePresenter: false)
        if previous.beginHostedAppearance(false) { pendingAppearance.append(previous) }
        hostedView?.removeFromSuperview()
        hostedView = nil
        hostedController = nil
    }

    package func controllerPages(over pages: [UInt32]?) -> [UInt32] {
        (pages ?? [previewPageID]) + presentations.map(\.backgroundID)
    }

    func beginSubviewAppearance(
        _ view: UIView, under container: UIView, appearing: Bool, excluding destination: UIView? = nil
    ) {
        for controller in view.containedControllers() {
            guard let parent = controller.parent, parent.shouldAutomaticallyForwardAppearanceMethods,
                  parent.wantsAppearance, let parentView = parent.viewIfLoaded, container.isDescendant(of: parentView),
                  destination?.isDescendant(of: parentView) != true, controller.beginHostedAppearance(appearing) else { continue }
            pendingAppearance.append(controller)
        }
    }

    package func finishSubviewAppearance() {
        let controllers = pendingAppearance
        pendingAppearance.removeAll()
        for controller in controllers { controller.endAppearanceTransition() }
    }

    package func flushControllerUpdates() throws {
        // Clients can initiate another transition in an appearance callback or completion.
        for _ in 0..<64 {
            try prepareRootController()
            for presentation in presentations {
                presentation.presentedView?.frame = presentation.frameOfPresentedViewInContainerView
            }
            try layoutHierarchy()
            finishSubviewAppearance()
            if !presentationRequests.isEmpty {
                try presentationRequests.removeFirst()()
                continue
            }
            if pendingAppearance.isEmpty, hostedController === (isHidden ? nil : rootViewController) { return }
        }
        throw PreviewFailure("UIKit controller lifecycle did not settle after 64 updates.")
    }
}

public final class UIApplication: UIResponder {
    public struct LaunchOptionsKey: RawRepresentable, Hashable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
    }

    public static let shared = UIApplication()
    public private(set) var delegate: (any UIApplicationDelegate)?
    private var sceneDelegate: (any UIWindowSceneDelegate)?
    fileprivate var keyWindow: UIWindow?
    private weak var renderedWindow: UIWindow?
    private var renderedViewport: CGSize?

    fileprivate func screen(launching type: any UIApplicationDelegate.Type, viewport: CGSize) throws -> Screen {
        if delegate == nil {
            try launch(type, viewport: viewport)
            guard keyWindow?.rootViewController != nil else {
                throw PreviewFailure("The UIKit app did not show a window with a root view controller. Call makeKeyAndVisible().")
            }
        }
        guard let window = keyWindow else {
            throw PreviewFailure("The UIKit app did not show a window with a root view controller. Call makeKeyAndVisible().")
        }
        if let previous = renderedWindow, previous !== window {
            try previous.unhostRootController()
            previous.finishSubviewAppearance()
        }
        if renderedWindow === window, let previousViewport = renderedViewport,
           previousViewport != viewport, window.bounds.size == previousViewport {
            window.frame.size = viewport
        }
        window.windowScene?.viewport = viewport
        renderedWindow = window
        renderedViewport = viewport
        try window.flushControllerUpdates()
        let base = try window.previewTree(size: viewport, enabled: true, excluding: window.presentationViews)
        let (tree, controls) = try window.presentationSnapshot(over: base.0, controls: base.1)
        return Screen(title: window.hostedController?.title ?? "UIKit app ready", root: tree, controls: controls,
                      navigationPages: window.controllerPages(over: nil))
    }

    private func launch(_ type: any UIApplicationDelegate.Type, viewport: CGSize) throws {
        let delegate = type.init()
        self.delegate = delegate
        guard notifyLaunch(delegate) else {
            throw PreviewFailure("The UIKit app declined to finish launching.")
        }
        guard keyWindow == nil else { return }
        try connectScene(delegate, viewport: viewport, requiresSceneDelegate: true)
    }

    package func launchSwiftUI(_ delegate: any UIApplicationDelegate) {
        self.delegate = delegate
        // A WindowGroup starts without a URL or user activity to accept or reject.
        _ = notifyLaunch(delegate)
    }

    package func connectSwiftUI(_ delegate: any UIApplicationDelegate, viewport: CGSize) throws {
        try connectScene(delegate, viewport: viewport, requiresSceneDelegate: false)
    }

    private func notifyLaunch(_ delegate: any UIApplicationDelegate) -> Bool {
        _ = delegate.application(self, willFinishLaunchingWithOptions: nil)
        return delegate.application(self, didFinishLaunchingWithOptions: nil)
    }

    private func connectScene(
        _ delegate: any UIApplicationDelegate, viewport: CGSize, requiresSceneDelegate: Bool
    ) throws {
        let session = UISceneSession()
        let options = UIScene.ConnectionOptions()
        let configuration = delegate.application(self, configurationForConnecting: session, options: options)
        guard let delegateType = configuration.delegateClass as? any UIWindowSceneDelegate.Type else {
            if !requiresSceneDelegate && configuration.delegateClass == nil { return }
            throw PreviewFailure("Set UISceneConfiguration.delegateClass to a UIWindowSceneDelegate, or show the window from the app delegate.")
        }
        let scene = UIWindowScene()
        scene.viewport = viewport
        let sceneDelegate = delegateType.init()
        self.sceneDelegate = sceneDelegate
        sceneDelegate.scene(scene, willConnectTo: session, options: options)
    }
}

@MainActor
package protocol PreviewWebView: AnyObject {
    func previewDocument() throws -> WebDocument?
    func handlePreviewEvent(_ event: WebEvent)
}

@MainActor
package protocol PreviewEmbeddedView: AnyObject {
    func previewContent(size: CGSize, enabled: Bool) throws -> (Element, [UInt32: Control])
}

@MainActor
protocol PreviewSelectableCell: AnyObject {
    func previewTap() -> (label: String, action: @MainActor () -> Void)?
}

extension UIView {
    package func previewTree(
        size: CGSize, enabled: Bool, origin: CGPoint = .zero, excluding: Set<ObjectIdentifier> = []
    ) throws -> (Element, [UInt32: Control]) {
        invalidatePreviewMeasurements()
        try layoutHierarchy()
        var snapshot = WindowSnapshot(root: self, excludedViews: excluding)
        var elements: [PositionedElement] = []
        try snapshot.collect(self, at: origin, enabled: enabled, into: &elements)
        if UIDragInteraction.validateSource(in: self, controls: snapshot.controls) {
            return try previewTree(size: size, enabled: enabled, origin: origin, excluding: excluding)
        }
        return (.positioned(width: size.width, height: size.height, children: elements), snapshot.controls)
    }
}

@MainActor
private struct WindowSnapshot {
    let root: UIView
    let excludedViews: Set<ObjectIdentifier>
    var controls: [UInt32: Control] = [:]

    mutating func collect(
        _ view: UIView, at origin: CGPoint, enabled: Bool, depth: Int = 0,
        swipeRow: ListSwipeRow? = nil,
        into elements: inout [PositionedElement]
    ) throws {
        guard depth < 64 else { throw PreviewFailure("UIKit view hierarchy exceeds 64 levels.") }
        // The owning scroll view renders its refresh control above the scrolling content.
        guard !view.isHidden, !(view is UIRefreshControl), !excludedViews.contains(ObjectIdentifier(view)) else { return }
        let frame = view.frame.offsetBy(dx: origin.x, dy: origin.y)
        let enabled = enabled && view.isUserInteractionEnabled
        guard view.layer.cornerRadius.isFinite, view.layer.borderWidth.isFinite else {
            throw PreviewFailure("UIKit layer corner radius and border width must be finite.")
        }
        let shape = ShapeSpec(radius: max(0, view.layer.cornerRadius), continuous: view.layer.cornerCurve == .continuous)
        let recognizers = enabled ? view.previewGestureRecognizers.filter(\.isEnabled) : []
        let drag = enabled ? view.interactions.compactMap { $0 as? UIDragInteraction }.first { $0.isEnabled } : nil
        let listMotion = (view as? UITableView)?.listMotion ?? (view as? UICollectionView)?.listMotion
        if view.clipsToBounds || !recognizers.isEmpty || drag != nil || swipeRow != nil ||
           view.previewListTransitionID != nil || listMotion != nil {
            guard !frame.isEmpty else { return }
            var children: [PositionedElement] = []
            try collectContents(view, in: CGRect(origin: .zero, size: frame.size), shape: shape,
                                enabled: enabled, depth: depth, into: &children)
            var content = Element.positioned(width: frame.width, height: frame.height, children: children)
            if let swipeRow, let scroll = view.superview as? UIScrollView, let scrollID = scroll.previewScrollID {
                content = try swipeRow.swipes.render(
                    swipeRow, cell: view, scrollID: scrollID, size: frame.size,
                    layoutDirection: scroll.effectiveUserInterfaceLayoutDirection, content: content, controls: &controls
                )
            }
            for recognizer in recognizers.reversed() {
                guard let spec = try recognizer.previewSpec() else { continue }
                try validatePreviewGesture(spec)
                let id = Self.id(for: &recognizer.previewID)
                controls[id] = .gesture { [weak recognizer] event in recognizer?.receive(event) }
                let priority: GesturePriority = recognizer.cancelsTouchesInView ? .high : .passive
                content = .gesture(id: id, spec: spec, priority: priority, child: content)
            }
            if let drag {
                controls[drag.previewDragID] = .gesture { [weak drag, weak root, excludedViews] event in
                    guard let root else { return }
                    drag?.receive(event, in: root, excluding: excludedViews)
                }
                let spec = GestureSpec.longPress(minimumDuration: 0.35, maximumDistance: 10,
                                                 reportsPressing: true, reportsMovement: true)
                content = .gesture(id: drag.previewDragID, spec: spec, priority: .high, child: content)
            }
            if view.clipsToBounds { content = .clip(spec: shape, child: content) }
            if let id = view.previewListTransitionID {
                content = .transition(id: "uikit-list-cell-\(id)", spec: .init(x: 0, y: 0, fades: true), child: content)
            }
            if let listMotion { content = listMotion.scope(content) }
            elements.append(PositionedElement(frame: frame, element: content))
        } else {
            try collectContents(view, in: frame, shape: shape, enabled: enabled, depth: depth, into: &elements)
        }
    }

    private mutating func collectContents(
        _ view: UIView, in frame: CGRect, shape: ShapeSpec, enabled: Bool, depth: Int,
        into elements: inout [PositionedElement]
    ) throws {
        if !frame.isEmpty {
            let color = view.backgroundColor ?? (view.previewIsMoving ? .systemBackground : nil)
            if let color, color.rgbaComponents.w != 0 {
                let id = Self.id(for: &view.previewBackgroundID)
                let fill = view.layer.cornerRadius > 0
                    ? Element.shape(id: id, spec: shape, rgba: color.rgba, stroke: nil)
                    : Element.fill(id: id, rgba: color.rgba)
                elements.append(PositionedElement(frame: frame, element: fill))
            }
            if enabled, let cell = view as? any PreviewSelectableCell, let tap = cell.previewTap() {
                let id = Self.id(for: &view.previewContentID)
                controls[id] = .tap(tap.action)
                let hitArea = Element.button(id: id, label: "", enabled: true, accessibilityLabel: tap.label, plain: true)
                elements.append(PositionedElement(frame: frame, element: hitArea))
            }
            if let hosted = view as? any PreviewEmbeddedView {
                let (element, actions) = try hosted.previewContent(size: frame.size, enabled: enabled)
                controls.merge(actions) { _, latest in latest }
                elements.append(PositionedElement(frame: frame, element: element))
            } else if let webView = view as? any PreviewWebView, let document = try webView.previewDocument() {
                let id = Self.id(for: &view.previewContentID)
                controls[id] = .web { [weak webView] event in webView?.handlePreviewEvent(event) }
                elements.append(PositionedElement(frame: frame, element: .webView(id: id, document: document)))
            } else if let imageView = view as? UIImageView, let image = imageView.previewImage {
                let id = Self.id(for: &view.previewContentID)
                let content = Element.image(id: id, path: try PreviewBitmaps.resource(image.previewPath), resizable: true,
                                            aspectRatio: nil, contentMode: nil)
                elements.append(PositionedElement(frame: imageView.imageFrame(for: image, inside: frame), element: content))
            } else if let slider = view as? UISlider {
                let id = Self.id(for: &view.previewContentID)
                let interactive = enabled && slider.isEnabled
                if interactive {
                    controls[id] = .slider { [weak slider] event in slider?.handlePreviewSlider(event) }
                } else {
                    slider.cancelPreviewTracking()
                }
                elements += try slider.previewElements(in: frame, enabled: interactive)
                elements.append(PositionedElement(frame: frame, element: .slider(
                    id: id, range: SliderRange(minimum: slider.minimumValue, maximum: slider.maximumValue,
                                               value: slider.previewValue),
                    enabled: interactive, accessibilityLabel: slider.accessibilityLabel
                )))
            } else if let element = try content(of: view, enabled: enabled) {
                elements.append(PositionedElement(frame: frame, element: element))
            }
        }
        let swipeRows: [ObjectIdentifier: ListSwipeRow]
        if enabled, !frame.isEmpty {
            swipeRows = (view as? UITableView)?.previewSwipeRows()
                ?? (view as? UICollectionView)?.previewSwipeRows() ?? [:]
        } else {
            swipeRows = [:]
        }
        let scrollView = view as? UIScrollView
        let refresh = scrollView.flatMap { $0.isScrollEnabled ? $0.visibleRefreshControl : nil }
        if let scroll = scrollView, enabled, !frame.isEmpty,
           !swipeRows.isEmpty || (scroll.isScrollEnabled &&
                                  (refresh != nil || scroll.contentSize.width > frame.width || scroll.contentSize.height > frame.height)) {
            let size = scroll.contentSize
            guard size.width.isFinite, size.height.isFinite else {
                throw PreviewFailure("UIScrollView contentSize must be finite.")
            }
            let horizontal = size.width > frame.width
            let vertical = size.height > frame.height || refresh != nil
            let axis = horizontal && vertical ? "both" : horizontal ? "horizontal" : "vertical"
            let id = Self.id(for: &scroll.previewScrollID)
            controls[id] = .scroll { [weak scroll] revision, offset, finished in
                scroll?.recordScrollOffset(offset, revision: revision, finished: finished) ?? false
            }
            var children: [PositionedElement] = []
            for child in view.subviews {
                try collect(child, at: .zero, enabled: enabled, depth: depth + 1,
                            swipeRow: swipeRows[ObjectIdentifier(child)], into: &children)
            }
            let content = Element.positioned(width: max(frame.width, size.width),
                                             height: max(frame.height, size.height), children: children)
            let canSwipe = !swipeRows.isEmpty
            let canPull = refresh.map { $0.isEnabled && $0.isUserInteractionEnabled && !$0.isRefreshing } ?? false
            let gestures = canSwipe || canPull ? ListGestures(swipe: canSwipe, refresh: canPull) : nil
            var surface = Element.scroll(id: id, axis: axis, position: scroll.previewScrollPosition,
                                         listGestures: gestures, scrollEnabled: scroll.isScrollEnabled ? nil : false,
                                         child: content)
            if let refresh {
                surface = refresh.previewPull.surface(above: surface, refreshing: refresh.isRefreshing)
                if canPull {
                    let pullID = Self.id(for: &refresh.previewGestureID)
                    controls[pullID] = .gesture { [weak scroll, weak refresh] event in
                        guard let scroll, let refresh, scroll.visibleRefreshControl === refresh else { return }
                        guard scroll.isScrollEnabled, scroll.contentOffset.y <= 0 else {
                            refresh.previewPull.reset()
                            return
                        }
                        refresh.receivePull(event)
                    }
                    surface = .gesture(id: pullID, spec: .pullToRefresh(scrollID: id), priority: .normal, child: surface)
                }
            }
            elements.append(PositionedElement(frame: frame, element: surface))
        } else {
            let childOrigin = CGPoint(x: frame.minX - view.bounds.minX, y: frame.minY - view.bounds.minY)
            for child in view.subviews {
                try collect(child, at: childOrigin, enabled: enabled, depth: depth + 1, into: &elements)
            }
        }
        let borderWidth = view.layer.borderWidth
        if !frame.isEmpty, borderWidth > 0, let color = view.layer.borderColor, color.rgbaComponents.w != 0 {
            let id = Self.id(for: &view.previewBorderID)
            let stroke = borderWidth < min(frame.width, frame.height) / 2
                ? StrokeSpec(width: borderWidth, inset: true, cap: "butt", join: "miter", dash: [], phase: 0)
                : nil
            let components = color.rgbaComponents
            let border = Element.shape(id: id, spec: shape,
                                       rgba: [components.x, components.y, components.z, components.w], stroke: stroke)
            elements.append(PositionedElement(frame: frame, element: border))
        }
    }

    private mutating func content(of view: UIView, enabled: Bool) throws -> Element? {
        if let label = view as? UILabel {
            let id = Self.id(for: &view.previewContentID)
            let text = Element.text(
                id: id, label: label.text ?? "", ink: Array(label.textColor.rgba.prefix(3)),
                font: label.previewFont, layout: label.previewTextLayout
            )
            if enabled, let cell = label.superview?.superview as? UITableViewCell, cell.previewSelection != nil,
               label === cell.textLabel || label === cell.detailTextLabel {
                return .accessibilityHidden(child: text)
            }
            if enabled, let list = label.superview as? UIListContentView, list.ownsLabel(label),
               let cell = list.superview?.superview as? any PreviewSelectableCell, cell.previewTap() != nil {
                return .accessibilityHidden(child: text)
            }
            return text
        }
        guard let control = view as? UIControl else { return nil }
        let id = Self.id(for: &view.previewContentID)
        let enabled = enabled && control.isEnabled
        let accessibilityLabel = control.accessibilityLabel

        switch control {
        case let button as UIButton:
            if enabled {
                controls[id] = .tap { [weak button] in button?.sendActions(for: [.touchUpInside, .primaryActionTriggered]) }
            }
            return .button(id: id, label: button.currentTitle ?? "", enabled: enabled,
                           accessibilityLabel: accessibilityLabel, plain: button.backgroundColor == nil ? nil : true)
        case let toggle as UISwitch:
            if enabled {
                controls[id] = .tap { [weak toggle] in
                    guard let toggle else { return }
                    toggle.isOn.toggle()
                    toggle.sendActions(for: .valueChanged)
                }
            }
            return .toggle(id: id, label: "", checked: toggle.isOn, enabled: enabled, accessibilityLabel: accessibilityLabel)
        case let field as UITextField:
            if enabled {
                controls[id] = .edit { [weak field] value in
                    guard let field else { return }
                    field.text = value
                    field.sendActions(for: .editingChanged)
                }
            }
            if let search = field as? UISearchBar.Field {
                return search.previewElement(id: id, enabled: enabled, controls: &controls)
            }
            return .textField(id: id, label: field.placeholder ?? "", value: field.text ?? "", enabled: enabled,
                              accessibilityLabel: accessibilityLabel)
        default:
            throw PreviewFailure("Unsupported UIKit control: \(type(of: control)).")
        }
    }

    private static func id(for stored: inout UInt32?) -> UInt32 {
        if let stored { return stored }
        let id = Preview.allocateViewID()
        stored = id
        return id
    }
}
#endif
