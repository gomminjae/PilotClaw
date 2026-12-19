import SwiftUI

@main
struct SheetApp: App {
    var body: some Scene {
        WindowGroup { SheetHost() }
    }
}

private struct SheetItem: Identifiable {
    let id: String
    var title: String
}

private struct SheetHost: View {
    @State private var name = ""
    @State private var isShowingSheet = false
    @State private var sheetDismissals = 0
    @State private var item: SheetItem?
    @State private var itemDismissals = 0
    @State private var backgroundTaps = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                TextField("Collection name", text: $name)
                Button("Background taps: \(backgroundTaps)") { backgroundTaps += 1 }
                ForEach(1...6, id: \.self) { index in
                    Text("Collection \(index)").frame(height: 44)
                }
                Button("Open sheet") { isShowingSheet = true }
                    .sheet(isPresented: $isShowingSheet, onDismiss: { sheetDismissals += 1 }) {
                        SheetSettings(closeBinding: { isShowingSheet = false })
                    }
                Text("Sheet dismissals: \(sheetDismissals)")
                Button("Open item A") { item = SheetItem(id: "A", title: "Item A") }
                    .sheet(item: $item, onDismiss: { itemDismissals += 1 }) { value in
                        ItemSheet(item: value, update: { item = $0 })
                    }
                Text("Item dismissals: \(itemDismissals)")
                ForEach(7...20, id: \.self) { index in
                    Text("Collection \(index)").frame(height: 44)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(16)
        }
        .background(Color(red: 0, green: 0.8, blue: 0.8))
        .presentationDetents([.height(80)])
        .presentationBackground(Color.red)
    }
}

private struct SheetSettings: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented
    @State private var detent = PresentationDetent.height(330)
    @State private var marks = 0
    @State private var locked = true
    @State private var nested = false
    let closeBinding: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            Text(isPresented ? "Sheet presented" : "Unexpected presentation state")
            Text(detent == .large ? "Large detent" : detent == .medium ? "Medium detent" : "Fixed detent")
            Button("Marks: \(marks)") { marks += 1 }
            Button("Set large") { detent = .large }
            Button(locked ? "Unlock drag dismissal" : "Lock drag dismissal") { locked.toggle() }
            Button("Open nested sheet") { nested = true }
                .sheet(isPresented: $nested) {
                    NestedSheet()
                }
            Button("Close by binding", action: closeBinding)
            Button("Close sheet") { dismiss() }
        }
        .buttonStyle(.plain)
        .foregroundColor(.black)
        .padding(.horizontal, 16)
        .presentationDetents([.height(330), .medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(38)
        .presentationBackground(Color(red: 1, green: 0.8, blue: 0.4))
        .interactiveDismissDisabled(locked)
    }
}

private struct NestedSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack {
            Button("Close nested sheet") { dismiss() }
                .presentationDetents([.height(140)])
                .presentationDragIndicator(.hidden)
        }
        .presentationCornerRadius(0)
        .presentationBackground(Color(red: 0.4, green: 0.6, blue: 1))
    }
}

private struct ItemSheet: View {
    let item: SheetItem
    let update: (SheetItem?) -> Void

    var body: some View {
        NavigationStack {
            ItemSheetContent(item: item, update: update)
        }
        .presentationDetents([.medium, .large])
    }
}

private struct ItemSheetContent: View {
    @Environment(\.dismiss) private var dismiss
    @State private var marks = 0
    let item: SheetItem
    let update: (SheetItem?) -> Void

    var body: some View {
        VStack(spacing: 4) {
            Text(item.title)
            Button("Item marks: \(marks)") { marks += 1 }
            Button("Update item") { update(SheetItem(id: item.id, title: "Updated \(item.id)")) }
            Button("Replace with B") { update(SheetItem(id: "B", title: "Item B")) }
            Button("Close item") { dismiss() }
        }
    }
}
