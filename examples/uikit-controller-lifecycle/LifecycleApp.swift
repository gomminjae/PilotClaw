import UIKit

@main
final class LifecycleApp: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = LifecycleScene.self
        return configuration
    }
}

final class LifecycleScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        let controller = LifecycleController()
        self.window = window
        window.rootViewController = controller
        window.makeKeyAndVisible()
        #if !os(WASI)
        if ProcessInfo.processInfo.arguments.contains("--verify-lifecycle") {
            Task {
                do {
                    try await controller.verifyOnSimulator()
                } catch {
                    preconditionFailure("Simulator lifecycle check failed: \(error)")
                }
            }
        }
        #endif
    }
}

private class TrackedController: UIViewController {
    var events: [String] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        events.append("load")
        view.backgroundColor = .systemBackground
    }

    override func willMove(toParent parent: UIViewController?) {
        super.willMove(toParent: parent)
        events.append(parent == nil ? "will remove" : "will add")
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        events.append(parent == nil ? "did remove" : "did add")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        events.append("will appear")
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        precondition(view.window != nil)
        events.append("did appear")
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        events.append("will disappear")
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        events.append("did disappear")
    }

    func count(_ event: String) -> Int { events.filter { $0 == event }.count }
}

private final class LifecycleController: TrackedController {
    let child = TrackedController()
    let unmounted = TrackedController()
    let status = UILabel()
    var modal: TrackedController?
    var completionPassed = false

    override func viewDidLoad() {
        super.viewDidLoad()
        status.frame = CGRect(x: 24, y: 76, width: 300, height: 32)
        view.addSubview(status)
        install(child)
        addChild(unmounted)
        unmounted.didMove(toParent: self)
        button("Check containment", y: 124) { [weak self] in self?.checkContainment() }
        button("Remove child", y: 174) { [weak self] in self?.removeChild() }
        button("Reattach child", y: 224) { [weak self] in self?.installChildAgain() }
        button("Present full screen", y: 274) { [weak self] in self?.showModal(.fullScreen) }
        button("Present sheet", y: 324) { [weak self] in self?.showModal(.pageSheet) }
    }

    private func button(_ title: String, y: CGFloat, action: @escaping () -> Void) {
        addButton(title, to: view, y: y, action: action)
    }

    private func install(_ controller: TrackedController) {
        addChild(controller)
        controller.view.frame = CGRect(x: 24, y: 379, width: 220, height: 24)
        view.addSubview(controller.view)
        controller.didMove(toParent: self)
    }

    func checkContainment() {
        precondition(child.parent === self && children.contains(child))
        precondition(child.view.window === view.window && !unmounted.isViewLoaded)
        precondition(child.events.prefix(3).elementsEqual(["will add", "load", "did add"]))
        precondition(child.count("will appear") == child.count("did appear"))
        precondition(child.count("load") == 1)
        status.text = "Child appearances \(child.count("did appear"))"
    }

    func removeChild() {
        child.willMove(toParent: nil)
        child.view.removeFromSuperview()
        child.removeFromParent()
        precondition(child.parent == nil && !children.contains(child) && child.view.window == nil)
        status.text = "Child removed"
    }

    func installChildAgain() {
        guard child.parent == nil else { return }
        install(child)
        status.text = "Child reattached"
    }

    func showModal(_ style: UIModalPresentationStyle) {
        let controller = TrackedController()
        controller.modalPresentationStyle = style
        controller.loadViewIfNeeded()
        addButton("Dismiss modal", to: controller.view, y: 90) { [weak self] in self?.dismissModal() }
        let prepared = controller.presentationController
        completionPassed = false
        modal = controller
        child.present(controller, animated: false) { [weak self, weak controller] in
            guard let self, let controller else { return }
            precondition(self.presentedViewController === controller && self.child.presentedViewController === controller)
            precondition(controller.presentingViewController === self && controller.parent == nil)
            precondition(controller.presentationController === prepared)
            precondition(prepared?.presentedViewController === controller && prepared?.presentingViewController === self)
            precondition(prepared?.containerView != nil)
            precondition(controller.events.suffix(2).elementsEqual(["will appear", "did appear"]))
            precondition(!controller.isBeingPresented)
            if style == .fullScreen {
                precondition(self.events.suffix(2).elementsEqual(["will disappear", "did disappear"]))
            } else {
                precondition(self.view.window != nil)
            }
            self.completionPassed = true
        }
    }

    func dismissModal() {
        guard let controller = modal else { return }
        precondition(completionPassed)
        controller.dismiss(animated: false) { [weak self, weak controller] in
            guard let self, let controller else { return }
            precondition(self.presentedViewController == nil && self.child.presentedViewController == nil)
            precondition(controller.presentingViewController == nil && controller.activePresentationController == nil)
            precondition(controller.events.suffix(2).elementsEqual(["will disappear", "did disappear"]))
            precondition(controller.view.window == nil && !controller.isBeingDismissed)
            self.modal = nil
            self.status.text = "Modal dismissed"
        }
    }

    #if !os(WASI)
    func verifyOnSimulator() async throws {
        try await Task.sleep(for: .seconds(1))
        checkContainment()
        precondition(status.text == "Child appearances 1")
        removeChild()
        try await Task.sleep(for: .milliseconds(300))
        precondition(child.count("did disappear") == 1)
        installChildAgain()
        try await Task.sleep(for: .milliseconds(300))
        checkContainment()
        precondition(status.text == "Child appearances 2")
        for style: UIModalPresentationStyle in [.fullScreen, .pageSheet] {
            showModal(style)
            try await Task.sleep(for: .milliseconds(500))
            dismissModal()
            try await Task.sleep(for: .milliseconds(500))
            precondition(status.text == "Modal dismissed" && modal == nil)
        }
        checkContainment()
        precondition(status.text == "Child appearances 3")
        FileHandle.standardError.write(Data("NATIVE LIFECYCLE PASSED\n".utf8))
    }
    #endif
}

@MainActor
private func addButton(_ title: String, to view: UIView, y: CGFloat, action: @escaping () -> Void) {
    let button = UIButton(type: .system)
    button.frame = CGRect(x: 24, y: y, width: 230, height: 40)
    button.setTitle(title, for: .normal)
    button.addAction(UIAction { _ in action() }, for: .touchUpInside)
    view.addSubview(button)
}
