import SwiftUI

@main
struct CoverApp: App {
    var body: some Scene {
        WindowGroup { CoverHost() }
    }
}

private struct CoverHost: View {
    @State private var name = ""
    @State private var isShowingCover = false
    @State private var dismissals = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                TextField("Collection name", text: $name)
                ForEach(1...15, id: \.self) { row in
                    Text("Collection \(row)").frame(height: 30)
                }
                Button("Open cover") { isShowingCover = true }
                    .fullScreenCover(isPresented: $isShowingCover, onDismiss: { dismissals += 1 }) {
                        CoverScreen()
                    }
                Text("Main dismissals: \(dismissals)")
            }
            .padding(.horizontal, 24)
        }
    }
}

private struct CoverItem: Identifiable {
    let id: String
}

private struct CoverScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented
    @State private var marks = 0
    @State private var item: CoverItem?
    @State private var dismissals = 0

    var body: some View {
        VStack(spacing: 12) {
            Text(isPresented ? "Full-screen cover" : "Unexpected presentation state")
            ZStack(alignment: .bottomTrailing) {
                Color(red: 0.12, green: 0.24, blue: 0.38).frame(width: 180, height: 112)
                Button("Parent marks: \(marks)") { marks += 1 }
                    .frame(width: 156, height: 44)
            }
            Button("Open item A") { item = CoverItem(id: "A") }
                .fullScreenCover(item: $item, onDismiss: { dismissals += 1 }) { selected in
                    ItemCover(item: selected, replace: { item = CoverItem(id: "B") })
                }
            Text("Item dismissals: \(dismissals)")
            Button("Close cover") { dismiss() }
        }
    }
}

private struct ItemCover: View {
    @Environment(\.dismiss) private var dismiss
    @State private var marks = 0
    let item: CoverItem
    let replace: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text("Item \(item.id)")
            Button("Item marks: \(marks)") { marks += 1 }
            if item.id == "A" { Button("Replace with B", action: replace) }
            Button("Close item") { dismiss() }
        }
    }
}
