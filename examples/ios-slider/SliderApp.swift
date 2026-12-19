import SwiftUI
import UIKit

@main
struct SliderApp: App {
    var body: some Scene {
        WindowGroup("Embedded slider") { SliderScreen() }
    }
}

@MainActor
private struct SliderScreen {
    @State private var fontSize: Float = 3
    @State private var commits = 0
    @State private var wide = false

    nonisolated init() {}

    var body: some View {
        VStack(spacing: 12) {
            Text("Font size \(Int(fontSize * 100)) after \(commits) actions")
            FontSizeSlider(value: $fontSize, commits: $commits)
                .frame(width: wide ? 280 : 240, height: 52)
            Button("Widen") { wide = true }
        }
        .background(Color.white)
    }
}

#if os(WASI)
extension SliderScreen: @preconcurrency View {}
#else
extension SliderScreen: View {}
#endif

private final class TrackSlider: UISlider {
    override func trackRect(forBounds bounds: CGRect) -> CGRect {
        var rect = super.trackRect(forBounds: bounds)
        rect.origin.x += 24
        rect.size.width -= 64
        rect.origin.y = bounds.midY + 4
        rect.size.height = 8
        return rect
    }
}

private struct FontSizeSlider: UIViewRepresentable {
    @Binding var value: Float
    @Binding var commits: Int

    final class Coordinator {
        var value: Binding<Float>
        var commits: Binding<Int>

        init(value: Binding<Float>, commits: Binding<Int>) {
            self.value = value
            self.commits = commits
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(value: $value, commits: $commits) }

    func makeUIView(context: Context) -> UISlider {
        let slider = TrackSlider(frame: .zero)
        slider.accessibilityLabel = "Font size"
        slider.minimumValue = 2
        slider.maximumValue = 6
        slider.value = value
        slider.isContinuous = false
        slider.minimumTrackTintColor = UIColor(red: 0, green: 0.6, blue: 0.2, alpha: 1)
        slider.maximumTrackTintColor = UIColor(red: 0, green: 0.2, blue: 0.8, alpha: 1)
        let normal = UIImage(named: "SliderThumb")!
        let highlighted = UIImage(named: "SliderThumbPressed")!
        slider.setThumbImage(normal, for: .normal)
        slider.setThumbImage(highlighted, for: .highlighted)
        precondition(slider.thumbImage(for: .normal) === normal)
        precondition(slider.thumbImage(for: .highlighted) === highlighted)
        let coordinator = context.coordinator
        slider.addAction(UIAction { action in
            guard let sender = action.sender as? UISlider else { return }
            coordinator.value.wrappedValue = sender.value
            coordinator.commits.wrappedValue += 1
        }, for: .valueChanged)
        return slider
    }

    func updateUIView(_ uiView: UISlider, context: Context) {
        context.coordinator.value = $value
        context.coordinator.commits = $commits
        if uiView.value != value { uiView.value = value }
    }
}
