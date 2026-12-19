import SwiftUI
import UIKit

@main
final class HostingApp: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = HostingScene.self
        return configuration
    }
}

final class HostingScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        let controller = ContainerController()
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        #if !os(WASI)
        if ProcessInfo.processInfo.arguments.contains("--verify-hosting") {
            Task {
                do { try await controller.verifyOnSimulator() }
                catch { preconditionFailure("Native hosting check failed: \(error)") }
            }
        }
        #endif
    }
}

@MainActor
private final class HostingProbe {
    var appears = 0
    var disappears = 0
    var count = 0
    var increment: (() -> Void)?
    var dismiss: (() -> Void)?
}

@MainActor
private struct HostedPanel {
    let title: String
    let probe: HostingProbe
    var isModal = false
    @State private var count = 0
    @State private var input = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 6) {
            Text(title)
            Button("Count \(count)", action: increment)
                .accessibilityLabel(isModal ? "Modal counter" : "Hosted counter")
            TextField("Hosted input", text: $input)
            Text("Input \(input)")
            if isModal {
                Button("Dismiss hosted panel") { dismiss() }
            } else {
                EmbeddedLabel()
            }
        }
        .frame(width: count == 0 ? 180 : 200, height: 168)
        .onAppear {
            probe.appears += 1
            probe.increment = increment
            probe.dismiss = isModal ? { dismiss() } : nil
        }
        .onDisappear {
            probe.disappears += 1
            probe.increment = nil
            probe.dismiss = nil
        }
    }

    private func increment() {
        count += 1
        probe.count = count
    }
}

#if os(WASI)
extension HostedPanel: @preconcurrency View {}
#else
extension HostedPanel: View {}
#endif

private struct EmbeddedLabel: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        let label = UILabel()
        label.frame = CGRect(x: 0, y: 0, width: 126, height: 21)
        label.text = "Embedded UIKit"
        let controller = UIViewController()
        controller.view = label
        return controller
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, uiViewController: UIViewController, context: Context) -> CGSize? {
        CGSize(width: 126, height: 21)
    }
}

private final class TrackedHost: UIHostingController<HostedPanel> {
    private(set) var appearanceEvents: [String] = []

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        precondition(view.window != nil)
        appearanceEvents.append("appeared")
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        appearanceEvents.append("disappeared")
    }
}

private final class ContainerController: UIViewController {
    let childProbe = HostingProbe()
    let modalProbe = HostingProbe()
    let status = UILabel()
    lazy var child = TrackedHost(rootView: HostedPanel(title: "Initial root", probe: childProbe))
    var modal: TrackedHost?
    var presentationCompleted = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "UIKit hosting SwiftUI"
        view.backgroundColor = .systemBackground
        precondition(child.rootView.title == "Initial root" && !child.isViewLoaded)
        guard let mark = UIImage(named: "HostingMark.png") else { preconditionFailure("Missing HostingMark.png") }
        let image = UIHostingController(rootView: Image(uiImage: mark))
        let imageSize = image.sizeThatFits(in: CGSize(width: 260, height: 220))
        precondition(imageSize == CGSize(width: 12, height: 8), "Unexpected image size: \(imageSize)")
        child.rootView = HostedPanel(title: "Contained panel", probe: childProbe)
        installChild()
        button("Replace root", x: 8, y: 8) { [weak self] in self?.replaceRoot() }
        button("Check size", x: 164, y: 8) { [weak self] in self?.reportSize() }
        button("Toggle containment", x: 8, y: 52) { [weak self] in self?.toggleContainment() }
        button("Present hosted panel", x: 164, y: 52) { [weak self] in self?.presentPanel() }
        button("Make hosted root", x: 8, y: 96) { [weak self] in self?.makeHostedRoot() }
        status.frame = CGRect(x: 164, y: 98, width: 148, height: 32)
        view.addSubview(status)
        reportSize()
    }

    private func button(_ title: String, x: CGFloat, y: CGFloat, action: @escaping () -> Void) {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.frame = CGRect(x: x, y: y, width: 148, height: 40)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        view.addSubview(button)
    }

    private func installChild() {
        addChild(child)
        child.view.frame = CGRect(x: 40, y: 145, width: 240, height: 200)
        view.addSubview(child.view)
        child.didMove(toParent: self)
        precondition(child.parent === self && children.contains(child))
    }

    private func toggleContainment() {
        if child.parent == nil {
            precondition(child.appearanceEvents.last == "disappeared" && childProbe.disappears > 0)
            installChild()
        } else {
            child.willMove(toParent: nil)
            child.view.removeFromSuperview()
            child.removeFromParent()
            precondition(child.parent == nil && child.view.window == nil && !children.contains(child))
        }
    }

    private func replaceRoot() {
        let loaded = child.view
        child.rootView = HostedPanel(title: "Replaced panel", probe: childProbe)
        precondition(child.view === loaded && child.rootView.title == "Replaced panel")
    }

    private func reportSize() {
        let size = child.sizeThatFits(in: CGSize(width: 260, height: 220))
        status.text = "Size \(Int(size.width)) × \(Int(size.height))"
    }

    private func presentPanel() {
        let host = TrackedHost(rootView: HostedPanel(title: "Modal panel", probe: modalProbe, isModal: true))
        modal = host
        presentationCompleted = false
        host.modalPresentationStyle = .fullScreen
        present(host, animated: false) { [weak self, weak host] in
            guard let self, let host else { return }
            precondition(self.presentedViewController === host && host.presentingViewController === self)
            precondition(host.appearanceEvents == ["appeared"])
            self.presentationCompleted = true
        }
    }

    private func makeHostedRoot() {
        if presentationCompleted {
            precondition(presentedViewController == nil && modal?.view.window == nil)
            precondition(modal?.appearanceEvents == ["appeared", "disappeared"] && modalProbe.disappears == 1)
        }
        view.window?.rootViewController = TrackedHost(rootView: HostedPanel(title: "Window root", probe: HostingProbe()))
    }

    #if !os(WASI)
    func verifyOnSimulator() async throws {
        try await Task.sleep(for: .milliseconds(800))
        precondition(childProbe.appears == 1 && child.appearanceEvents == ["appeared"])
        precondition(child.view.window === view.window && child.view.bounds.size == CGSize(width: 240, height: 200))
        precondition(status.text == "Size 180 × 168")
        childProbe.increment?()
        precondition(childProbe.count == 1)
        replaceRoot()
        try await Task.sleep(for: .milliseconds(200))
        reportSize()
        precondition(status.text == "Size 200 × 168" && childProbe.appears == 1)
        toggleContainment()
        try await Task.sleep(for: .milliseconds(200))
        precondition(childProbe.disappears == 1 && child.appearanceEvents.last == "disappeared")
        installChild()
        try await Task.sleep(for: .milliseconds(200))
        precondition(childProbe.appears == 2 && child.appearanceEvents.last == "appeared")
        presentPanel()
        try await Task.sleep(for: .milliseconds(400))
        precondition(presentationCompleted && modalProbe.appears == 1)
        modalProbe.increment?()
        precondition(modalProbe.count == 1)
        guard let dismiss = modalProbe.dismiss else { preconditionFailure("Missing the SwiftUI dismiss action") }
        dismiss()
        for _ in 0..<50 {
            if presentedViewController == nil && modalProbe.disappears == 1 { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        precondition(presentedViewController == nil && modal?.view.window == nil, "SwiftUI dismissal did not settle")
        precondition(modalProbe.disappears == 1 && modal?.appearanceEvents == ["appeared", "disappeared"])
        precondition(child.view.window === view.window && child.appearanceEvents.last == "appeared")
        let window = view.window
        makeHostedRoot()
        try await Task.sleep(for: .milliseconds(200))
        let root = window?.rootViewController as? TrackedHost
        precondition(root?.view.window === window && root?.rootView.title == "Window root")
        NSLog("PILOTCLAW_NATIVE_HOSTING_PASSED")
    }
    #endif
}
