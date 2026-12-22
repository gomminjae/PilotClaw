import UIKit

@main
final class TabsApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        let tabs = UITabBarController()
        tabs.viewControllers = [CounterScreen(name: "Library"), CounterScreen(name: "Queue")]
        window.rootViewController = tabs
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class CounterScreen: UIViewController {
    private let name: String
    private var count = 0
    private var appearances = 0
    private let status = UILabel(frame: CGRect(x: 20, y: 18, width: 280, height: 42))

    init(name: String) {
        self.name = name
        super.init(nibName: nil, bundle: nil)
        tabBarItem = UITabBarItem(title: name, image: nil, tag: 0)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.addSubview(status)
        addButton("Add item", y: 76) { [weak self] in
            guard let self else { return }
            count += 1
            refresh()
        }
        addButton("Select queue", y: 130) { [weak self] in self?.tabBarController?.selectedIndex = 1 }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        appearances += 1
        refresh()
    }

    private func refresh() {
        status.text = "\(name) items \(count), appearances \(appearances)"
    }

    private func addButton(_ title: String, y: CGFloat, action: @escaping () -> Void) {
        let button = UIButton(type: .system)
        button.frame = CGRect(x: 20, y: y, width: 280, height: 44)
        button.setTitle(title, for: .normal)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        view.addSubview(button)
    }
}
