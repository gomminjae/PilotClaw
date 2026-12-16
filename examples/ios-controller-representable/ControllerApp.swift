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
    nonisolated init() {}
}

@MainActor
private struct ControllerScreen {
    @State private var count = 0
    @State private var wide = false
    @State private var present = true
    @State private var lifecycleText = ""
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
