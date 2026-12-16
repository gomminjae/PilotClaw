import QuartzCore
import SwiftUI
import UIKit

@main
struct RepresentableApp: App {
    var body: some Scene {
        WindowGroup("Embedded UIKit") { RepresentableScreen() }
    }
}

@MainActor
private final class Lifecycle {
    var mounted = 0
    var dismantled = 0
    nonisolated init() {}
}

@MainActor
private struct RepresentableScreen {
    @State private var count = 0
    @State private var wide = false
    @State private var present = true
    @State private var enabled = true
    @State private var clipsCorners = false
    @State private var lifecycleText = ""
    private let lifecycle = Lifecycle()

    nonisolated init() {}

    var body: some View {
        VStack(spacing: 12) {
            if present {
                EmbeddedButton(count: $count, lifecycle: lifecycle, clipsCorners: clipsCorners)
                    .frame(width: wide ? 240 : 140, height: 64)
                    .disabled(!enabled)
            }
            Text("Count \(count)")
            Button("Widen") { wide = true }
            Button(clipsCorners ? "Show overflow" : "Clip corners") { clipsCorners.toggle() }
            Button(enabled ? "Disable" : "Enable") { enabled.toggle() }
            Button(present ? "Remove" : "Reinsert") { present.toggle() }
            Button("Read lifecycle") {
                lifecycleText = "Mounted \(lifecycle.mounted), dismantled \(lifecycle.dismantled)"
            }
            Text(lifecycleText)
        }
        .background(Color.white)
    }
}

#if os(WASI)
extension RepresentableScreen: @preconcurrency View {}
#else
extension RepresentableScreen: View {}
#endif

private struct EmbeddedButton: UIViewRepresentable {
    @Binding var count: Int
    let lifecycle: Lifecycle
    let clipsCorners: Bool

    final class Coordinator {
        var count: Binding<Int>
        let lifecycle: Lifecycle

        init(count: Binding<Int>, lifecycle: Lifecycle) {
            self.count = count
            self.lifecycle = lifecycle
        }
    }

    final class ButtonHost: UIView {
        let button = UIButton(type: .system)

        override func layoutSubviews() {
            super.layoutSubviews()
            button.frame = bounds.insetBy(dx: 8, dy: 6)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(count: $count, lifecycle: lifecycle)
    }

    func makeUIView(context: Context) -> ButtonHost {
        lifecycle.mounted += 1
        let host = ButtonHost()
        host.backgroundColor = .black
        let layer: CALayer = host.layer
        layer.cornerRadius = 32
        layer.borderWidth = 3
        layer.borderColor = UIColor(red: 1, green: 0, blue: 1, alpha: 1).cgColor
        host.button.backgroundColor = UIColor(cgColor: CGColor(red: 0, green: 1, blue: 1, alpha: 1))
        let coordinator = context.coordinator
        host.button.addAction(UIAction { _ in
            coordinator.count.wrappedValue += 1
        }, for: .touchUpInside)
        host.addSubview(host.button)
        return host
    }

    func updateUIView(_ uiView: ButtonHost, context: Context) {
        context.coordinator.count = $count
        uiView.clipsToBounds = clipsCorners
        uiView.button.setTitle("UIKit \(count)", for: .normal)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ButtonHost, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    static func dismantleUIView(_ uiView: ButtonHost, coordinator: Coordinator) {
        coordinator.lifecycle.dismantled += 1
    }
}
