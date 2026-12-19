import SwiftUI

@main
struct DividerApp: App {
    var body: some Scene {
        WindowGroup("Dividers") { DividerList() }
    }
}

private struct DividerList: View {
    @State private var top = 0
    @State private var left = 0
    @State private var right = 0
    @State private var overlay = 0

    var body: some View {
        List {
            VStack(alignment: .leading, spacing: 0) {
                counter("Top", count: $top, width: 200, height: 40)
                Divider().padding(.horizontal, 12)
                HStack(spacing: 0) {
                    counter("Left", count: $left, width: 70, height: 40)
                    Divider().padding(.vertical, 6)
                    counter("Right", count: $right, width: 70, height: 40)
                }
                counter("Overlay", count: $overlay, width: 200, height: 40)
                    .overlay(Divider().frame(width: 140).offset(y: 0.1))
            }
            .background(Color.white)
            ForEach(1...12, id: \.self) { number in
                Text("Row \(number)")
            }
        }
    }

    private func counter(_ title: String, count: Binding<Int>, width: Double, height: Double) -> some View {
        Button {
            count.wrappedValue += 1
        } label: {
            Text("\(title): \(count.wrappedValue)")
                .foregroundColor(.black)
                .frame(width: width, height: height)
        }
        .buttonStyle(.plain)
    }
}
