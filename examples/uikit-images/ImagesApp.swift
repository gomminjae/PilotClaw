import UIKit

@main
final class ImagesApp: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Bundled Images", sessionRole: session.role)
        configuration.delegateClass = ImagesScene.self
        return configuration
    }
}

final class ImagesScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = ImagesController()
        window.makeKeyAndVisible()
        self.window = window
    }
}

final class ImagesController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1)
        guard let landscape = UIImage(named: "landscape"),
              let portrait = UIImage(named: "portrait.png"),
              UIImage(named: "missing") == nil else {
            title = "Bundled image unavailable"
            return
        }

        let fit = UIImageView(image: landscape)
        fit.contentMode = .scaleAspectFit
        fit.backgroundColor = .black

        let fill = UIImageView(image: landscape)
        fill.contentMode = .scaleAspectFill
        fill.clipsToBounds = true
        fill.backgroundColor = .black

        let intrinsic = UIImageView(image: landscape)
        let button = UIButton(type: .system)
        button.setTitle("Switch image", for: .normal)
        button.addAction(UIAction { [weak fit, weak fill, weak intrinsic] _ in
            let image = fit?.image === landscape ? portrait : landscape
            fit?.image = image
            fill?.image = image
            intrinsic?.image = image
        }, for: .touchUpInside)
        for subview in [fit, fill, intrinsic, button] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }

        NSLayoutConstraint.activate([
            fit.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            fit.topAnchor.constraint(equalTo: view.topAnchor, constant: 48),
            fit.widthAnchor.constraint(equalToConstant: 72),
            fit.heightAnchor.constraint(equalToConstant: 72),
            fill.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 132),
            fill.topAnchor.constraint(equalTo: fit.topAnchor),
            fill.widthAnchor.constraint(equalTo: fit.widthAnchor),
            fill.heightAnchor.constraint(equalTo: fit.heightAnchor),
            intrinsic.leadingAnchor.constraint(equalTo: fit.leadingAnchor),
            intrinsic.topAnchor.constraint(equalTo: view.topAnchor, constant: 140),
            button.leadingAnchor.constraint(equalTo: fill.leadingAnchor),
            button.topAnchor.constraint(equalTo: intrinsic.topAnchor),
        ])
    }
}
