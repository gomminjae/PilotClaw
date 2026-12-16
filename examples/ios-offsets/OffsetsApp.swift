import SwiftUI

@main
struct OffsetsApp: App {
    var body: some Scene {
        WindowGroup("Circles and offsets") { OffsetsScreen() }
    }
}

struct OffsetsScreen: View {
    @State private var shifted: Bool

    init(shifted: Bool = false) {
        _shifted = State(initialValue: shifted)
    }

    var body: some View {
        VStack(spacing: 16) {
            CircleSamples(shifted: shifted)
            Button {
                shifted.toggle()
            } label: {
                Text(shifted ? "Return" : "Shift")
                    .foregroundColor(.white)
                    .frame(width: 96, height: 32)
                    .background(Color(red: 0, green: 0, blue: 1))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .offset(x: shifted ? 28 : 0)
        }
        .frame(width: 320, height: 420)
    }
}

private struct CircleSamples: View {
    let shifted: Bool
    private let red = Color(red: 1, green: 0, blue: 0)
    private let blue = Color(red: 0, green: 0, blue: 1)
    private let green = Color(red: 0, green: 1, blue: 0)
    private let yellow = Color(red: 1, green: 1, blue: 0)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Circle()
                    .fill(red)
                    .frame(width: 96, height: 48)
                    .offset(shifted ? CGSize(width: 16, height: 8) : .zero)
                    .background(blue)
                Rectangle()
                    .fill(green)
                    .frame(width: 48, height: 48)
            }
            HStack(spacing: 0) {
                Circle()
                    .strokeBorder(yellow, lineWidth: 4)
                    .frame(width: 96, height: 48)
                    .background(blue)
                red
                    .frame(width: 96, height: 48)
                    .clipShape(Circle())
                    .background(blue)
            }
        }
    }
}
