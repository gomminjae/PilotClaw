import SwiftUI
import UIKit

@main
struct ControllerApp: App {
    var body: some Scene {
        WindowGroup("Embedded UIKit Controller") { ControllerScreen() }
    }
}

@MainActor
private final class Lifecycle {
    var mounted = 0
    var dismantled = 0
    var appearances = 0
    var disappearances = 0
    var removals = 0
    weak var controller: EmbeddedController.CounterController?
    nonisolated init() {}
}

@MainActor
private struct ControllerScreen {
    @State private var count = 0
    @State private var wide = false
    @State private var present = true
    @State private var lifecycleText = ""
    @State private var appearanceText = ""
    private let lifecycle = Lifecycle()

    nonisolated init() {}

    var body: some View {
        VStack(spacing: 12) {
            if present {
                EmbeddedController(count: $count, lifecycle: lifecycle)
                    .frame(width: wide ? 240 : 140, height: 48)
            }
            Text("Controller count \(count)")
            Button("Increment parent") { count += 1 }
            Button("Widen") { wide = true }
            Button(present ? "Remove controller" : "Reinsert controller") { present.toggle() }
            Button("Read controller lifecycle") {
                lifecycleText = "Controller mounts \(lifecycle.mounted), teardowns \(lifecycle.dismantled)"
            }
            Text(lifecycleText)
            Button("Read controller appearance") {
                appearanceText = "Appearances \(lifecycle.appearances), disappearances \(lifecycle.disappearances), removals \(lifecycle.removals)"
            }
            Text(appearanceText)
            Button("Present from controller") { lifecycle.controller?.showModal() }
        }
    }
}

#if os(WASI)
extension ControllerScreen: @preconcurrency View {}
#else
extension ControllerScreen: View {}
#endif

private struct EmbeddedController: UIViewControllerRepresentable {
    @Binding var count: Int
    let lifecycle: Lifecycle

    final class Coordinator {
        var count: Binding<Int>
        let lifecycle: Lifecycle

        init(count: Binding<Int>, lifecycle: Lifecycle) {
            self.count = count
            self.lifecycle = lifecycle
        }
    }

    final class CounterController: UIViewController {
        let button = UIButton(type: .system)
        weak var lifecycle: Lifecycle?
        weak var hostParent: UIViewController?

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            if let parent {
                precondition(self.parent === parent && parent.children.contains(self))
                hostParent = parent
            } else {
                precondition(self.parent == nil)
                lifecycle?.removals += 1
            }
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            precondition(parent != nil && parent === hostParent && view.window != nil)
            lifecycle?.appearances += 1
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            lifecycle?.disappearances += 1
        }

        func showModal() {
            let modal = UIViewController()
            modal.modalPresentationStyle = .fullScreen
            modal.view.backgroundColor = .systemBackground
            let dismiss = UIButton(type: .system)
            dismiss.setTitle("Dismiss embedded modal", for: .normal)
            dismiss.frame = CGRect(x: 24, y: 90, width: 230, height: 44)
            dismiss.addAction(UIAction { [weak modal] _ in modal?.dismiss(animated: false) }, for: .touchUpInside)
            modal.view.addSubview(dismiss)
            present(modal, animated: false) { [weak self, weak modal] in
                guard let self, let modal else { return }
                precondition(self.presentedViewController === modal && modal.presentingViewController != nil)
            }
        }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.addSubview(button)
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            button.frame = view.bounds.insetBy(dx: 12, dy: 8)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(count: $count, lifecycle: lifecycle)
    }

    func makeUIViewController(context: Context) -> CounterController {
        lifecycle.mounted += 1
        let controller = CounterController()
        let coordinator = context.coordinator
        controller.lifecycle = lifecycle
        lifecycle.controller = controller
        controller.button.addAction(UIAction { _ in
            coordinator.count.wrappedValue += 1
        }, for: .touchUpInside)
        return controller
    }

    func updateUIViewController(_ uiViewController: CounterController, context: Context) {
        context.coordinator.count = $count
        uiViewController.button.setTitle("Controller \(count)", for: .normal)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiViewController: CounterController, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    static func dismantleUIViewController(_ uiViewController: CounterController, coordinator: Coordinator) {
        coordinator.lifecycle.dismantled += 1
    }
}
