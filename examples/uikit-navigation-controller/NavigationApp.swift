import UIKit

@main
final class NavigationApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        window.rootViewController = UINavigationController(rootViewController: Screen(level: 0))
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class Screen: UIViewController {
    private let level: Int
    private var appearances = 0
    private let status = UILabel(frame: CGRect(x: 20, y: 16, width: 280, height: 40))

    init(level: Int) {
        self.level = level
        super.init(nibName: nil, bundle: nil)
        title = level == 0 ? "Library" : "Detail \(level)"
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.addSubview(status)
        addButton("Push detail", y: 70) { [weak self] in
            guard let self else { return }
            navigationController?.pushViewController(Screen(level: level + 1), animated: false)
        }
        if level > 0 {
            addButton("Back to library", y: 122) { [weak self] in
                self?.navigationController?.popToRootViewController(animated: false)
            }
            addButton("Rename page", y: 174) { [weak self] in self?.navigationItem.title = "Renamed detail" }
            addButton("Hide navigation bar", y: 226) { [weak self] in
                self?.navigationController?.setNavigationBarHidden(true, animated: false)
            }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        appearances += 1
        status.text = "Screen \(level) appeared \(appearances) time(s)"
    }

    private func addButton(_ title: String, y: CGFloat, action: @escaping () -> Void) {
        let button = UIButton(type: .system)
        button.frame = CGRect(x: 20, y: y, width: 280, height: 44)
        button.setTitle(title, for: .normal)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        view.addSubview(button)
    }
}
