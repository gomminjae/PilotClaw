import UIKit

@main
final class StackApp: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Stack View", sessionRole: connectingSceneSession.role)
        configuration.delegateClass = StackScene.self
        return configuration
    }
}

final class StackScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = StackViewController()
        self.window = window
        window.makeKeyAndVisible()
    }
}

final class StackViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "UIKit Stack View"
        view.backgroundColor = .systemBackground

        let heading = UILabel()
        heading.text = "Stack View"

        let label = UILabel()
        label.text = "First"
        let extraLabel = UILabel()
        extraLabel.text = "Added"
        for item in [label, extraLabel] {
            item.backgroundColor = UIColor(red: 0.78, green: 0.88, blue: 0.99, alpha: 1)
            item.setContentHuggingPriority(.defaultHigh, for: .horizontal)
            item.setContentHuggingPriority(.defaultHigh, for: .vertical)
        }

        let switchAxis = UIButton(type: .system)
        switchAxis.setTitle("Switch axis", for: .normal)
        let stack = UIStackView(arrangedSubviews: [label, switchAxis])
        stack.axis = .horizontal
        stack.alignment = .fill
        stack.distribution = .fill
        stack.spacing = 12
        stack.backgroundColor = UIColor(red: 0.88, green: 0.92, blue: 0.96, alpha: 1)
        switchAxis.addAction(UIAction { [weak stack] _ in
            guard let stack else { return }
            stack.axis = stack.axis == .horizontal ? .vertical : .horizontal
        }, for: .primaryActionTriggered)

        let toggleItem = UIButton(type: .system)
        toggleItem.setTitle("Add item", for: .normal)
        toggleItem.addAction(UIAction { [weak stack, weak toggleItem] _ in
            guard let stack else { return }
            if extraLabel.superview === stack {
                stack.removeArrangedSubview(extraLabel)
                extraLabel.removeFromSuperview()
                toggleItem?.setTitle("Add item", for: .normal)
            } else {
                stack.addArrangedSubview(extraLabel)
                toggleItem?.setTitle("Remove item", for: .normal)
            }
        }, for: .touchUpInside)

        for item: UIView in [heading, stack, toggleItem] {
            item.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(item)
        }
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            heading.topAnchor.constraint(equalTo: guide.topAnchor, constant: 24),
            heading.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 20),
            stack.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -20),
            stack.heightAnchor.constraint(equalToConstant: 160),
            toggleItem.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: 16),
            toggleItem.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            toggleItem.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            toggleItem.heightAnchor.constraint(equalToConstant: 44),
        ])
    }
}
