import SwiftUI

@main
struct ListApp: App {
    var body: some Scene {
        WindowGroup("List Preview") {
            List {
                Text("Row counters").font(.headline)
                ForEach(1...30, id: \.self) { number in
                    CounterRow(number: number)
                }
            }
        }
    }
}

private struct CounterRow: View {
    let number: Int
    @State private var taps = 0

    var body: some View {
        Button("Row \(number): \(taps)") {
            taps += 1
        }
    }
}
