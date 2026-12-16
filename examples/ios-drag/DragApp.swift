import SwiftUI

@main
struct DragApp: App {
    var body: some Scene {
        WindowGroup("Drag and view identity") { DragScreen() }
    }
}

@MainActor
private struct DragScreen {
    @State private var translation = 0
    @State private var completed = 0
    @State private var taps = 0
    @State private var revision = 0
    @State private var changes = 0

    nonisolated init() {}

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Text("Drag \(translation)")
                Text("Completed \(completed)")
                Text("Taps \(taps)")
                Button("Tap or drag") { taps += 1 }
                    .accessibilityLabel("Drag target")
                    .frame(width: 180, height: 60)
                    .gesture(DragGesture(minimumDistance: 10)
                        .onChanged { translation = Int($0.translation.width.rounded()) }
                        .onEnded {
                            completed = Int($0.translation.width.rounded())
                            translation = 0
                        })
                Counter().id(revision)
                Button("Replace counter") { revision += 1 }
                Text("Changes \(changes)")
                Color.clear.frame(height: 500)
            }
            .onChange(of: revision) { _ in
                completed = 0
                changes += 1
            }
        }
    }
}

#if os(WASI)
extension DragScreen: @preconcurrency View {}
#else
extension DragScreen: View {}
#endif

private struct Counter: View {
    @State private var count = 0

    var body: some View {
        Button("Counter \(count)") { count += 1 }
    }
}
