import SwiftUI

@main
struct AccessibilityApp: App {
    var body: some Scene {
        WindowGroup("Accessibility and color") { AccessibilityScreen() }
    }
}

@MainActor
private struct AccessibilityScreen {
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var hidden = true
    @State private var hits = 0
    @State private var taskProgressed = false

    nonisolated init() {}

    var body: some View {
        VStack(spacing: 12) {
            Button("Hidden action") { hits += 1 }
                .accessibility(hidden: hidden)
            Button(hidden ? "Show action" : "Hide action") { hidden.toggle() }
            Button {} label: {
                HStack {
                    Text("Export")
                    Text("Decorative").accessibilityHidden(true)
                }
            }
            Text("Hits: \(hits)")
            Text(reducedMotion ? "Reduced motion" : "Standard motion")
            Text(taskProgressed ? "Motion task progressed" : "Motion task idle")
            Text(colorScheme == .dark ? "Dark appearance" : "Light appearance")
        }
        .foregroundColor(.white)
        .frame(width: 320, height: 420)
        .background(Color(uiColor: .previewBackground))
        .task(id: reducedMotion) {
            taskProgressed = false
            guard !reducedMotion else { return }
            do {
                try await Task.sleep(for: .milliseconds(120))
                taskProgressed = true
            } catch {}
        }
    }
}

private extension UIColor {
    static let previewBackground = UIColor { traits in
        if traits.userInterfaceStyle == .dark {
            return UIColor(red: 16.0 / 255, green: 32.0 / 255, blue: 48.0 / 255, alpha: 1)
        }
        return UIColor(red: 48.0 / 255, green: 80.0 / 255, blue: 112.0 / 255, alpha: 1)
    }
}

#if os(WASI)
extension AccessibilityScreen: @preconcurrency View {}
#else
extension AccessibilityScreen: View {}
#endif
