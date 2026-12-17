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
    open var rootViewController: UIViewController?
    open var windowScene: UIWindowScene?
    private weak var hostedView: UIView?

    public convenience init(windowScene: UIWindowScene) {
        self.init(frame: CGRect(origin: .zero, size: windowScene.viewport))
        self.windowScene = windowScene
    }

    open func makeKeyAndVisible() {
        isHidden = false
        UIApplication.shared.keyWindow = self
    }

    fileprivate func host(_ view: UIView) {
        guard hostedView !== view else { return }
        hostedView?.removeFromSuperview()
        addSubview(view)
        hostedView = view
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

    fileprivate func screen(launching type: any UIApplicationDelegate.Type, viewport: CGSize) throws -> Screen {
        if delegate == nil { try launch(type, viewport: viewport) }
        guard let window = keyWindow, !window.isHidden, let controller = window.rootViewController else {
            throw PreviewFailure("The UIKit app did not show a window with a root view controller. Call makeKeyAndVisible().")
        }

        let root = controller.view
        root.frame = window.bounds
        window.host(root)
        if window.needsLayout {
            controller.viewWillLayoutSubviews()
            try window.layoutHierarchy()
            controller.viewDidLayoutSubviews()
        }
        let (tree, controls) = try window.previewTree(size: viewport, enabled: true)
        return Screen(title: controller.title ?? "UIKit app ready", root: tree, controls: controls)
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

extension UIView {
    package func previewTree(
        size: CGSize, enabled: Bool, controller: UIViewController? = nil
    ) throws -> (Element, [UInt32: Control]) {
        if needsLayout {
            controller?.viewWillLayoutSubviews()
            try layoutHierarchy()
            controller?.viewDidLayoutSubviews()
        }
        var snapshot = WindowSnapshot()
        var elements: [PositionedElement] = []
        try snapshot.collect(self, at: .zero, enabled: enabled, into: &elements)
        return (.positioned(width: size.width, height: size.height, children: elements), snapshot.controls)
    }
}

@MainActor
private struct WindowSnapshot {
    var controls: [UInt32: Control] = [:]

    mutating func collect(
        _ view: UIView, at origin: CGPoint, enabled: Bool, depth: Int = 0,
        into elements: inout [PositionedElement]
    ) throws {
        guard depth < 64 else { throw PreviewFailure("UIKit view hierarchy exceeds 64 levels.") }
        guard !view.isHidden else { return }
        let frame = view.frame.offsetBy(dx: origin.x, dy: origin.y)
        let enabled = enabled && view.isUserInteractionEnabled
        guard view.layer.cornerRadius.isFinite, view.layer.borderWidth.isFinite else {
            throw PreviewFailure("UIKit layer corner radius and border width must be finite.")
        }
        let shape = ShapeSpec(radius: max(0, view.layer.cornerRadius), continuous: view.layer.cornerCurve == .continuous)
        let recognizers = enabled ? view.previewGestureRecognizers.filter(\.isEnabled) : []
        if view.clipsToBounds || !recognizers.isEmpty {
            guard !frame.isEmpty else { return }
            var children: [PositionedElement] = []
            try collectContents(view, in: CGRect(origin: .zero, size: frame.size), shape: shape,
                                enabled: enabled, depth: depth, into: &children)
            var content = Element.positioned(width: frame.width, height: frame.height, children: children)
            for recognizer in recognizers.reversed() {
                guard let spec = try recognizer.previewSpec() else { continue }
                try validatePreviewGesture(spec)
                let id = Self.id(for: &recognizer.previewID)
                controls[id] = .gesture { [weak recognizer] event in recognizer?.receive(event) }
                let priority: GesturePriority = recognizer.cancelsTouchesInView ? .high : .passive
                content = .gesture(id: id, spec: spec, priority: priority, child: content)
            }
            if view.clipsToBounds { content = .clip(spec: shape, child: content) }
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
            if let color = view.backgroundColor, color.rgbaComponents.w != 0 {
                let id = Self.id(for: &view.previewBackgroundID)
                let fill = view.layer.cornerRadius > 0
                    ? Element.shape(id: id, spec: shape, rgba: color.rgba, stroke: nil)
                    : Element.fill(id: id, rgba: color.rgba)
                elements.append(PositionedElement(frame: frame, element: fill))
            }
            if let webView = view as? any PreviewWebView, let document = try webView.previewDocument() {
                let id = Self.id(for: &view.previewContentID)
                controls[id] = .web { [weak webView] event in webView?.handlePreviewEvent(event) }
                elements.append(PositionedElement(frame: frame, element: .webView(id: id, document: document)))
            } else if let imageView = view as? UIImageView, let image = imageView.image {
                let id = Self.id(for: &view.previewContentID)
                let content = Element.image(id: id, path: try PreviewBitmaps.resource(image.previewPath), resizable: true,
                                            aspectRatio: nil, contentMode: nil)
                elements.append(PositionedElement(frame: imageView.imageFrame(for: image, inside: frame), element: content))
            } else if let element = try content(of: view, enabled: enabled) {
                elements.append(PositionedElement(frame: frame, element: element))
            }
        }
        if let scroll = view as? UIScrollView, scroll.isScrollEnabled, enabled, !frame.isEmpty,
           scroll.contentSize.width > frame.width || scroll.contentSize.height > frame.height {
            let size = scroll.contentSize
            guard size.width.isFinite, size.height.isFinite else {
                throw PreviewFailure("UIScrollView contentSize must be finite.")
            }
            let horizontal = size.width > frame.width
            let vertical = size.height > frame.height
            let axis = horizontal && vertical ? "both" : horizontal ? "horizontal" : "vertical"
            let id = Self.id(for: &scroll.previewScrollID)
            controls[id] = .scroll { [weak scroll] revision, offset in
                scroll?.recordScrollOffset(offset, revision: revision)
            }
            var children: [PositionedElement] = []
            for child in view.subviews {
                try collect(child, at: .zero, enabled: enabled, depth: depth + 1, into: &children)
            }
            let content = Element.positioned(width: max(frame.width, size.width),
                                             height: max(frame.height, size.height), children: children)
            let position = ScrollPosition(revision: scroll.previewScrollRevision, offset: scroll.contentOffset)
            elements.append(PositionedElement(frame: frame, element: .scroll(id: id, axis: axis, position: position, child: content)))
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
            return .text(
                id: id, label: label.text ?? "", ink: Array(label.textColor.rgba.prefix(3)),
                font: label.previewFont
            )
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
