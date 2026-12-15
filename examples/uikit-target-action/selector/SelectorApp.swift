import UIKit

@main
final class SelectorApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    private var taps = 0

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        let controller = UIViewController()
        controller.title = "UIKit selector target–action"
        controller.view.backgroundColor = .systemBackground

        let button = UIButton(type: .system)
        button.frame = CGRect(x: 24, y: 52, width: 272, height: 52)
        button.setTitle("Taps: 0", for: .normal)
        button.addTarget(self, action: #selector(countTap(_:)), for: .touchUpInside)

        // Register the other two UIKit signatures for the compiler probe.
        button.addTarget(self, action: #selector(handleTapWithoutSender), for: .touchUpInside)
        button.addTarget(self, action: #selector(handleTapWithEvent(_:forEvent:)), for: .touchUpInside)
        controller.view.addSubview(button)

        window.rootViewController = controller
        self.window = window
        window.makeKeyAndVisible()
        return true
    }

    @objc private func countTap(_ sender: UIButton) {
        taps += 1
        sender.setTitle("Taps: \(taps)", for: .normal)
    }

    @objc private func handleTapWithoutSender() {}

    @objc private func handleTapWithEvent(_ sender: UIButton, forEvent event: UIEvent?) {}
}
