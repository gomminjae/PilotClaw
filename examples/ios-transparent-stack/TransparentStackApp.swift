import SwiftUI

@main
struct TransparentStackApp: App {
    var body: some Scene {
        WindowGroup("Transparent Stack Children") { StackFixture() }
    }
}

private struct StackFixture: View {
    @State private var rows = ["A", "B", "C"]
    @State private var showExtras = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("Toggle extras") { showExtras.toggle() }
                Button("Reverse rows") { rows.reverse() }
            }

            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows, id: \.self) { row in
                    CounterRow(name: row)
                    if showExtras && row != rows.last {
                        Color.red.frame(width: 120, height: 1)
                    }
                }
            }

            HStack(alignment: .top, spacing: 6) {
                ForEach(0..<2) { index in
                    Group {
                        fixtureButton("Item \(index)")
                        if index == 0 {
                            TupleView((
                                fixtureButton("Extra"),
                                VStack(alignment: .leading, spacing: 3) {
                                    fixtureButton("Top")
                                    fixtureButton("Bottom")
                                }
                            ))
                        } else {
                            EmptyView()
                        }
                    }
                }
                fixtureButton("End")
            }
        }
        .buttonStyle(.plain)
    }

    private func fixtureButton(_ title: String) -> some View {
        Button {} label: {
            Text(title).frame(width: 54, height: 24)
        }
    }
}

private struct CounterRow: View {
    let name: String
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
        } label: {
            Text("Row \(name): \(taps)").frame(width: 120, height: 56)
        }
    }
}
