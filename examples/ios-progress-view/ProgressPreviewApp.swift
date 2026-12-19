import SwiftUI

@main
struct ProgressPreviewApp: App {
    var body: some Scene {
        WindowGroup("Progress views") { ProgressScreen() }
    }
}

@MainActor
private struct ProgressScreen {
    @State private var loading = true
    @State private var value: Float? = 2

    nonisolated init() {}

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 8) {
                if loading {
                    ProgressView()
                    ProgressView("Loading options…").tint(.red)
                    ProgressView()
                        .controlSize(.small)
                        .progressViewStyle(.circular)
                        .accessibilityLabel("Preparing")
                }
            }
            .frame(height: 128)

            ProgressView("Downloading", value: value, total: 5)
                .progressViewStyle(.linear)
                .frame(width: 180)
                .tint(.red)

            ProgressView(value: 0.5) { Text("Installing") } currentValueLabel: {
                Text("Half complete")
            }
            .frame(width: 140)

            ProgressView("Finishing", value: 0.75).frame(width: 100)

            HStack {
                Button("Advance") { value = 4 }
                Button("Clear value") { value = nil }
            }
            Button("Toggle loading") { loading.toggle() }
        }
        .foregroundColor(.black)
        .frame(width: 320, height: 420)
        .background(.white)
    }
}

#if os(WASI)
extension ProgressScreen: @preconcurrency View {}
#else
extension ProgressScreen: View {}
#endif
