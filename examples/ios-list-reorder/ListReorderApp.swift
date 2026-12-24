import SwiftUI

@main
struct ListReorderApp: App {
    var body: some Scene { WindowGroup { Board() } }
}

private struct Board: View {
    @State private var rows = ["Apple", "Berry", "Carrot"]
    @State private var dropped = "No drop"
    @State private var targeted = false
    @State private var lifted = false

    private func fruit() -> String {
        lifted = true
        return "Fruit"
    }

    var body: some View {
        VStack(spacing: 8) {
            Text(rows.joined(separator: ", "))
            HStack {
                Button("Fruit") {}
                    .frame(width: 120, height: 54)
                    .background(Color.blue)
                    .contentShape(Rectangle())
                    .draggable(fruit())
                Text(targeted ? "Release here" : "Drop fruit")
                    .frame(width: 132, height: 54)
                    .background(Color.gray)
                    .dropDestination(for: String.self) { values, point in
                        guard let fruit = values.first, point.x >= 0, point.x <= 132,
                              point.y >= 0, point.y <= 54 else { return false }
                        dropped = "Dropped \(fruit)"
                        return true
                    } isTargeted: { targeted = $0 }
            }
            Text(dropped)
            if lifted { Text("Fruit lifted") }
            List {
                ForEach(rows, id: \.self) { fruit in
                    Button(fruit) {}
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .onMove { source, destination in
                    rows.move(fromOffsets: source, toOffset: destination)
                }
            }
        }
    }
}
