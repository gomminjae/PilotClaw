import SwiftUI

@main
struct ContentShapeApp: App {
    var body: some Scene {
        WindowGroup {
            ContentShapeSamples()
        }
    }
}

struct ContentShapeSamples: View {
    @State private var result = "Ready"
    @State private var activations = 0

    private func record(_ label: String) {
        activations += 1
        result = "\(label) \(activations)"
    }

    private var dot: some View {
        Color(red: 1, green: 0, blue: 0).frame(width: 24, height: 24)
    }

    private var wideTile: some View {
        Color(red: 0, green: 0, blue: 1).frame(width: 120, height: 52)
    }

    private func tile(_ label: String) -> some View {
        wideTile.overlay(Text(label))
    }

    var body: some View {
        VStack(spacing: 8) {
            Text(result).frame(height: 24)
            HStack(spacing: 16) {
                dot.padding(.horizontal, 48).padding(.vertical, 14)
                    .contentShape(Rectangle())
                    .onTapGesture { record("Padded rectangle") }
                dot.contentShape(Rectangle())
                    .padding(.horizontal, 48).padding(.vertical, 14)
                    .onTapGesture { record("Inner rectangle") }
            }
            HStack(spacing: 16) {
                dot.frame(width: 120, height: 52)
                    .onTapGesture { record("Outer rectangle") }
                    .contentShape(Rectangle())
                wideTile.contentShape(Circle())
                    .onTapGesture { record("Circle gesture") }
            }
            HStack(spacing: 16) {
                Button { record("Label circle") } label: {
                    tile("Label circle").contentShape(Circle())
                }
                .buttonStyle(.plain)

                Button { record("Ordinary button") } label: {
                    tile("Ordinary button")
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 16) {
                ZStack {
                    Button { record("Underlying button") } label: {
                        tile("Underlying button")
                    }
                    .buttonStyle(.plain)

                    Button { record("Overlay circle") } label: {
                        tile("Overlay circle")
                    }
                    .buttonStyle(.plain)
                    .contentShape(Circle())
                }

                Button { record("Blocked button") } label: {
                    tile("Blocked button").contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .allowsHitTesting(false)
            }
            HStack(spacing: 16) {
                Button { record("Clipped button") } label: {
                    tile("Clipped button").contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .clipShape(Circle())
                .contentShape(Circle())

                Button { record("Priority button") } label: {
                    tile("Priority button").contentShape(Circle())
                }
                .buttonStyle(.plain)
                .highPriorityGesture(TapGesture().onEnded { record("Priority gesture") })
            }
            ScrollView {
                VStack(spacing: 0) {
                    Color.clear.frame(height: 80)
                    Button { record("Scrolled circle") } label: {
                        tile("Scrolled circle").contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    Color.clear.frame(height: 80)
                }
            }
            .frame(width: 256, height: 68)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
