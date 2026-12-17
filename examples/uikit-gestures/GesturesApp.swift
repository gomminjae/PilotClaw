import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        window.rootViewController = GestureController()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class GestureController: UIViewController {
    private let status = UILabel(frame: .init(x: 24, y: 14, width: 272, height: 38))
    private let tap = UITapGestureRecognizer()
    private let hold = UILongPressGestureRecognizer()
    private let pan = UIPanGestureRecognizer()
    private let swipe = UISwipeGestureRecognizer()
    private let pinch = UIPinchGestureRecognizer()
    private let rotate = UIRotationGestureRecognizer()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        status.text = "Ready"
        view.addSubview(status)
        hold.minimumPressDuration = 0.18
        swipe.direction = .left

        #if os(WASI)
        for recognizer in [tap, hold, pan, swipe, pinch, rotate] {
            recognizer.addAction(UIAction { [weak self] action in
                guard let gesture = action.sender as? UIGestureRecognizer else { return }
                self?.update(gesture)
            })
        }
        #else
        for recognizer in [tap, hold, pan, swipe, pinch, rotate] {
            recognizer.addTarget(self, action: #selector(update(_:)))
        }
        #endif

        for (index, recognizer) in [tap, hold, pan, swipe, pinch, rotate].enumerated() {
            let target = UIView(frame: CGRect(x: 24, y: 54 + index * 57, width: 272, height: 50))
            target.backgroundColor = .tertiarySystemGroupedBackground
            view.addSubview(target)
            target.addGestureRecognizer(recognizer)
        }
    }

    #if !os(WASI)
    @objc
    #endif
    private func update(_ recognizer: UIGestureRecognizer) {
        switch ObjectIdentifier(recognizer) {
        case ObjectIdentifier(tap):
            status.text = "Tapped X \(Int(tap.location(in: tap.view).x.rounded()))"
        case ObjectIdentifier(hold):
            if hold.state == .began { status.text = "Holding" }
            if hold.state == .ended { status.text = "Released" }
        case ObjectIdentifier(pan):
            if pan.state == .cancelled { status.text = "Pan cancelled" }
            if pan.state == .ended { status.text = "Pan \(Int(pan.translation(in: pan.view).x.rounded()))" }
        case ObjectIdentifier(swipe):
            status.text = "Swiped left"
        case ObjectIdentifier(pinch):
            if pinch.state == .ended { status.text = "Pinch \(Int((pinch.scale * 100).rounded()))" }
        case ObjectIdentifier(rotate):
            if rotate.state == .ended { status.text = "Rotation \(Int((rotate.rotation * 180 / .pi).rounded()))" }
        default:
            break
        }
    }
}
