import SwiftUI

@main
struct AnimationApp: App {
    var body: some Scene {
        WindowGroup("Geometry animation") { AnimationScreen() }
    }
}

@MainActor
private struct AnimationScreen {
    @State private var requested = false
    @State private var shifted = false
    @State private var hits = 0

    nonisolated init() {}

    var body: some View {
        VStack(spacing: 16) {
            Button {
                hits += 1
            } label: {
                Text("Marker")
                    .font(.system(size: 10))
                    .foregroundColor(.white)
                    .frame(width: 64, height: 44)
                    .background(Color(red: 0, green: 0, blue: 1))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .offset(x: shifted ? 60 : -60)

            HStack {
                Button("Animate") { requested = true }
                Button("Reverse") {
                    withAnimation(.linear(duration: 1)) { shifted = false }
                }
            }
            Text("Target: \(shifted ? "right" : "left")")
            Text("Hits: \(hits)")
        }
        .frame(width: 320, height: 420)
        .task(id: requested) {
            guard requested else { return }
            do {
                try await Task.sleep(for: .milliseconds(32))
                withAnimation(.easeInOut(duration: 1)) { shifted = true }
            } catch {}
        }
    }
}

#if os(WASI)
extension AnimationScreen: @preconcurrency View {}
#else
extension AnimationScreen: View {}
#endif
