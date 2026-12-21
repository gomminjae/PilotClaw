import SwiftUI

@main
struct ListActionsApp: App {
    var body: some Scene {
        WindowGroup("List Actions Preview") {
            ListActions()
        }
    }
}

private struct ListActions: View {
    @State private var rows = Array(1...24)
    @State private var completed = 0
    @State private var started = 0

    var body: some View {
        VStack(alignment: .leading) {
            Text("Refreshes: \(completed) / \(started)")
            List {
                ForEach(rows, id: \.self) { number in
                    ActionRow(number: number) {
                        rows.removeAll { $0 == number }
                    }
                }
            }
            .refreshable { @MainActor in
                started += 1
                try? await Task.sleep(for: .milliseconds(1200))
                if rows.count >= 2 { rows.swapAt(0, 1) }
                completed += 1
            }
        }
    }
}

private struct ActionRow: View {
    let number: Int
    let delete: () -> Void
    @State private var taps = 0
    @State private var starred = false

    var body: some View {
        Button("Row \(number): \(taps)\(starred ? " starred" : "")") { taps += 1 }
            .swipeActions(edge: .leading) {
                Button("Star \(number)") { starred.toggle() }
                    .tint(.indigo)
                    .disabled(number == 2)
            }
            .swipeActions(allowsFullSwipe: number == 3) {
                Button("Delete \(number)", role: .destructive, action: delete)
                Button("Add \(number)") { taps += 1 }
            }
    }
}
