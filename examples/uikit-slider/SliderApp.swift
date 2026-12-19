import UIKit

@main
final class SliderApp: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SliderScene.self
        return configuration
    }
}

private final class SliderScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = SliderController()
        window.makeKeyAndVisible()
        self.window = window
    }
}

private final class SliderController: UIViewController {
    private let slider = UISlider(frame: .init(x: 24, y: 100, width: 240, height: 48))
    private let report = UILabel(frame: .init(x: 24, y: 65, width: 260, height: 32))
    private var actions = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white
        report.textColor = .black
        view.addSubview(report)

        slider.accessibilityLabel = "Level"
        view.addSubview(slider)
        checkSliderAPI()
        slider.thumbTintColor = UIColor(red: 1, green: 0.25, blue: 0.5, alpha: 1)
        report.text = "Value \(Int(slider.value)) after \(actions) actions"

        let disabled = UISlider(frame: .init(x: 24, y: 161, width: 240, height: 48))
        disabled.accessibilityLabel = "Disabled level"
        disabled.value = 0.5
        disabled.isEnabled = false
        disabled.addAction(UIAction { _ in preconditionFailure("Disabled slider sent an action.") }, for: .valueChanged)
        view.addSubview(disabled)

        let animate = UIButton(type: .system)
        animate.frame = .init(x: 24, y: 218, width: 240, height: 44)
        animate.setTitle("Set Level to 75", for: .normal)
        animate.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            slider.setValue(75, animated: true)
            precondition(slider.value == 75)
        }, for: .touchUpInside)
        view.addSubview(animate)
    }

    private func checkSliderAPI() {
        precondition(slider.minimumValue == 0 && slider.maximumValue == 1 && slider.value == 0)
        precondition(slider.isContinuous && slider.isEnabled)
        let bounds = slider.bounds
        let track = slider.trackRect(forBounds: bounds)
        let first = slider.thumbRect(forBounds: bounds, trackRect: track, value: 0)
        let last = slider.thumbRect(forBounds: bounds, trackRect: track, value: 1)
        precondition(track.midY == bounds.midY && track.width > 0)
        precondition(first.midX < last.midX && first.midY == last.midY)

        slider.addAction(UIAction { [weak self] action in
            guard let self, let sender = action.sender as? UISlider else { return }
            actions += 1
            report.text = "Value \(Int(sender.value.rounded())) after \(actions) actions"
        }, for: .valueChanged)
        slider.minimumValue = 2
        precondition(slider.value == 2 && slider.maximumValue == 2)
        slider.maximumValue = 100
        slider.value = -1
        precondition(slider.value == 2)
        slider.setValue(200, animated: true)
        precondition(slider.value == 100)
        slider.maximumValue = -1
        precondition(slider.minimumValue == -1 && slider.value == -1)
        slider.minimumValue = 0
        slider.maximumValue = 100
        slider.setValue(25, animated: false)
        precondition(slider.value == 25 && actions == 0)
    }
}
