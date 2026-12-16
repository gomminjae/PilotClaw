import SwiftUI

@main
struct ShapesApp: App {
    var body: some Scene {
        WindowGroup("Shape samples") {
            ShapeSamples()
        }
    }
}

struct ShapeSamples: View {
    private let red = Color(red: 1, green: 0, blue: 0)
    private let yellow = Color(red: 1, green: 1, blue: 0)
    private let navy = Color(red: 0, green: 0, blue: 0.5)

    var body: some View {
        VStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 20)
                .fill(red)
                .overlay {
                    RoundedRectangle(cornerRadius: 20)
                        .strokeBorder(yellow, lineWidth: 4)
                }
                .frame(width: 112, height: 56)
                .background(navy)

            Image("opaque")
                .resizable()
                .scaledToFill()
                .frame(width: 96, height: 48)
                .clipped()
                .overlay(alignment: .topTrailing) {
                    Color.blue.frame(width: 12, height: 12)
                }
                .clipShape(.rect(cornerRadius: 20, style: .circular))
                .background(navy)
                .overlay(alignment: .bottomTrailing) {
                    red.frame(width: 8, height: 8)
                }

            Color.clear
                .frame(width: 112, height: 32)
                .background(red, in: RoundedRectangle(cornerRadius: 8, style: .circular))
                .border(yellow, width: 2.5)
        }
    }
}
