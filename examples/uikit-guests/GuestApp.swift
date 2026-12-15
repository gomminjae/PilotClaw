import UIKit

@main
final class GuestApp: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Guest List", sessionRole: connectingSceneSession.role)
        configuration.delegateClass = GuestScene.self
        return configuration
    }
}

final class GuestScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = GuestViewController()
        self.window = window
        window.makeKeyAndVisible()
    }
}

final class GuestViewController: UIViewController {
    private let heading = UILabel()
    private let shapingSample = UILabel()
    private let nameField = UITextField()
    private let confirmationLabel = UILabel()
    private let confirmation = UISwitch()
    private let add = UIButton(type: .system)
    private let reset = UIButton(type: .system)
    private let countLabel = UILabel()
    private let widthMode = UIButton(type: .system)
    private var preferredAddWidth: NSLayoutConstraint?
    private var compact = false
    private var guestCount = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "UIKit Guest List"
        view.backgroundColor = .systemBackground
        heading.text = "Guest List"
        shapingSample.text = "PilotClaw 한글 a\u{0308}\u{0301}"
        nameField.placeholder = "Guest name"
        confirmationLabel.text = "Confirmed"
        confirmation.accessibilityLabel = "Confirmed"
        add.setTitle("Add guest", for: .normal)
        reset.setTitle("Reset", for: .normal)
        widthMode.setTitle("Use compact width", for: .normal)

        nameField.addAction(UIAction { [weak self] _ in self?.updateControls() }, for: .editingChanged)
        confirmation.addAction(UIAction { [weak self] _ in self?.updateControls() }, for: .valueChanged)
        add.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            guestCount += 1
            nameField.text = ""
            confirmation.isOn = false
            updateControls()
        }, for: .touchUpInside)
        reset.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            guestCount = 0
            updateControls()
        }, for: .primaryActionTriggered)
        widthMode.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            compact.toggle()
            preferredAddWidth?.constant = compact ? -96 : 0
            widthMode.setTitle(compact ? "Use full width" : "Use compact width", for: .normal)
        }, for: .touchUpInside)

        let controls: [UIView] = [heading, shapingSample, nameField, confirmationLabel, confirmation, add, reset, countLabel, widthMode]
        for control in controls {
            control.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(control)
        }
        installConstraints()
        updateControls()
    }

    private func installConstraints() {
        let guide = view.safeAreaLayoutGuide
        let addWidth = add.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.85)
        addWidth.priority = .defaultHigh
        preferredAddWidth = addWidth

        NSLayoutConstraint.activate([
            heading.topAnchor.constraint(equalTo: guide.topAnchor, constant: 24),
            heading.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
            shapingSample.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 4),
            shapingSample.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
            nameField.topAnchor.constraint(equalTo: shapingSample.bottomAnchor, constant: 14),
            nameField.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 24),
            nameField.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -24),
            nameField.heightAnchor.constraint(equalToConstant: 44),
            confirmationLabel.topAnchor.constraint(equalTo: nameField.bottomAnchor, constant: 18),
            confirmationLabel.leadingAnchor.constraint(equalTo: nameField.leadingAnchor),
            confirmation.centerYAnchor.constraint(equalTo: confirmationLabel.centerYAnchor),
            confirmation.trailingAnchor.constraint(equalTo: nameField.trailingAnchor),
            add.topAnchor.constraint(equalTo: confirmation.bottomAnchor, constant: 20),
            add.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
            add.leadingAnchor.constraint(greaterThanOrEqualTo: nameField.leadingAnchor),
            add.trailingAnchor.constraint(lessThanOrEqualTo: nameField.trailingAnchor),
            add.heightAnchor.constraint(equalToConstant: 46),
            addWidth,
            countLabel.topAnchor.constraint(equalTo: add.bottomAnchor, constant: 14),
            countLabel.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
            reset.topAnchor.constraint(equalTo: countLabel.bottomAnchor, constant: 14),
            reset.leadingAnchor.constraint(equalTo: nameField.leadingAnchor),
            reset.trailingAnchor.constraint(equalTo: nameField.trailingAnchor),
            widthMode.topAnchor.constraint(equalTo: reset.bottomAnchor, constant: 12),
            widthMode.leadingAnchor.constraint(equalTo: nameField.leadingAnchor),
            widthMode.trailingAnchor.constraint(equalTo: nameField.trailingAnchor),
        ])
    }

    private func updateControls() {
        let name = (nameField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        add.isEnabled = !name.isEmpty && confirmation.isOn
        reset.isEnabled = guestCount > 0
        countLabel.text = "Guests: \(guestCount)"
    }
}
