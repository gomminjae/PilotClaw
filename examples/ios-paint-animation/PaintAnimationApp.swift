import SwiftUI

@main
struct PaintAnimationApp: App {
    var body: some Scene {
        WindowGroup { PaintAnimationDemo() }
    }
}

private struct PaintAnimationDemo: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var activeDot = 0
    @State private var detail = false

    private let red = Color(red: 1, green: 0, blue: 0)
    private let blue = Color(red: 0, green: 0, blue: 1)
    private let green = Color(red: 0, green: 1, blue: 0)

    private var color: Color { [red, blue, green][activeDot] }
    private var colorName: String { ["Red", "Blue", "Green"][activeDot] }
    private var translucentColor: Color { color.opacity([0, 1, 0.5][activeDot]) }

    var body: some View {
        ZStack {
            Color.black
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Button("Red") { activeDot = 0 }
                    Button("Blue") { activeDot = 1 }
                    Button("Green") { activeDot = 2 }
                }
                Button(detail ? "Hide detail" : "Show detail") { detail.toggle() }
                Text("Selected: \(colorName)").foregroundColor(.white)
                Text(reduceMotion ? "Reduced motion" : "Standard motion")
                    .foregroundColor(.white)
            }
            .offset(y: -125)

            ZStack {
                HStack(spacing: 16) {
                    ForEach(0..<3, id: \.self) { index in
                        Circle().fill(index == activeDot ? red : blue)
                            .frame(width: 52, height: 52)
                    }
                }
                .offset(y: -34)
                HStack(spacing: 16) {
                    Circle().fill(color)
                        .frame(width: 52, height: 52)
                    Circle().fill(translucentColor)
                        .frame(width: 52, height: 52)
                        .background(Color.black)
                    Circle().fill(translucentColor)
                        .frame(width: 52, height: 52)
                        .background(Color.white)
                }
                .offset(y: 44)
                if detail {
                    Text("Detail").foregroundColor(.white).offset(y: 96)
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: activeDot)

            Circle().fill(color)
                .frame(width: 52, height: 52)
                .offset(y: 145)
        }
        .frame(width: 320, height: 420)
    }
}
