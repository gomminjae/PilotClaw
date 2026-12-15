#if os(WASI)
import Foundation
import PilotClawRuntime

@MainActor
public protocol UIApplicationDelegate: AnyObject {
    init()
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
        try window.layoutHierarchy()

        var snapshot = WindowSnapshot()
        try snapshot.collect(window, at: .zero, enabled: true)
        let tree = Element.positioned(
            width: viewport.width, height: viewport.height, children: snapshot.elements
        )
        return Screen(title: controller.title ?? "UIKit app ready", root: tree, controls: snapshot.controls)
    }

    private func launch(_ type: any UIApplicationDelegate.Type, viewport: CGSize) throws {
        let delegate = type.init()
        self.delegate = delegate
        guard delegate.application(self, didFinishLaunchingWithOptions: nil) else {
            throw PreviewFailure("The UIKit app declined to finish launching.")
        }
        guard keyWindow == nil else { return }

        let session = UISceneSession()
        let options = UIScene.ConnectionOptions()
        let configuration = delegate.application(self, configurationForConnecting: session, options: options)
        guard let delegateType = configuration.delegateClass as? any UIWindowSceneDelegate.Type else {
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
private struct WindowSnapshot {
    private static var nextID: UInt32 = 1
    var elements: [PositionedElement] = []
    var controls: [UInt32: Control] = [:]

    mutating func collect(_ view: UIView, at origin: CGPoint, enabled: Bool, depth: Int = 0) throws {
        guard depth < 64 else { throw PreviewFailure("UIKit view hierarchy exceeds 64 levels.") }
        guard !view.isHidden else { return }
        let frame = view.frame.offsetBy(dx: origin.x, dy: origin.y)
        let enabled = enabled && view.isUserInteractionEnabled
        if !frame.isEmpty {
            if let color = view.backgroundColor, color.rgba.last != 0 {
                let id = try Self.id(for: &view.previewBackgroundID)
                elements.append(PositionedElement(frame: frame, element: .fill(id: id, rgba: color.rgba)))
            }
            if let element = try content(of: view, enabled: enabled) {
                elements.append(PositionedElement(frame: frame, element: element))
            }
        }
        let childOrigin = CGPoint(x: frame.minX - view.bounds.minX, y: frame.minY - view.bounds.minY)
        for child in view.subviews {
            try collect(child, at: childOrigin, enabled: enabled, depth: depth + 1)
        }
    }

    private mutating func content(of view: UIView, enabled: Bool) throws -> Element? {
        if let label = view as? UILabel {
            let id = try Self.id(for: &view.previewContentID)
            return .text(id: id, label: label.text ?? "", ink: Array(label.textColor.rgba.prefix(3)))
        }
        guard let control = view as? UIControl else { return nil }
        let id = try Self.id(for: &view.previewContentID)
        let enabled = enabled && control.isEnabled
        let accessibilityLabel = control.accessibilityLabel

        switch control {
        case let button as UIButton:
            if enabled {
                controls[id] = .tap { [weak button] in button?.sendActions(for: [.touchUpInside, .primaryActionTriggered]) }
            }
            return .button(id: id, label: button.currentTitle ?? "", enabled: enabled, accessibilityLabel: accessibilityLabel)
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

    private static func id(for stored: inout UInt32?) throws -> UInt32 {
        if let stored { return stored }
        guard nextID < .max else { throw PreviewFailure("UIKit view identifiers are exhausted.") }
        let id = nextID
        nextID += 1
        stored = id
        return id
    }
}
#endif
