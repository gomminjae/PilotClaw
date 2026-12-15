import UIKit

@main
final class ActionApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    private var taps = 0

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        let controller = UIViewController()
        controller.title = "UIKit UIAction"
        controller.view.backgroundColor = .systemBackground

        let button = UIButton(type: .system)
        button.frame = CGRect(x: 24, y: 52, width: 272, height: 52)
        button.setTitle("Taps: 0", for: .normal)
        button.addAction(UIAction { [weak self] action in
            guard let sender = action.sender as? UIButton else { return }
            self?.countTap(sender)
        }, for: .touchUpInside)
        controller.view.addSubview(button)

        window.rootViewController = controller
        self.window = window
        window.makeKeyAndVisible()
        return true
    }

    private func countTap(_ sender: UIButton) {
        taps += 1
        sender.setTitle("Taps: \(taps)", for: .normal)
    }
}
