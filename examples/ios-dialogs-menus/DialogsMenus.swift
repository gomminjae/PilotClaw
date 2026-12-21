import SwiftUI

@main
struct DialogsMenusApp: App {
    var body: some Scene {
        WindowGroup("Document actions") { DocumentActions() }
    }
}

private struct Document: Identifiable {
    let id: String
}

private struct DocumentActions: View {
    @State private var alert = false
    @State private var confirmation = false
    @State private var showsPopover = false
    @State private var selected: Document?
    @State private var result = "No action"
    @State private var cancellations = 0
    @State private var backgroundTaps = 0

    private let document = Document(id: "Field notes")

    var body: some View {
        VStack(spacing: 12) {
            Button("Show alert") { alert = true }
                .alert(Text("Delete document?"), isPresented: $alert, presenting: document) { document in
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        result = "Deleted \(document.id)"
                    }
                    Button("Keep document", role: .cancel) { cancellations += 1 }
                } message: { document in
                    Text("\(document.id) will be removed.")
                }
            Button("Show confirmation") { confirmation = true }
                .confirmationDialog("File actions", isPresented: $confirmation, titleVisibility: .hidden) {
                    Button(role: .destructive) { result = "Archived" } label: { Text("Archive") }
                    Button("Dismiss options", role: .cancel) { cancellations += 1 }
                    Button("Unavailable") { result = "Unexpected action" }.disabled(true)
                } message: {
                    Text("Choose what to do with this file.")
                }
            Button("Show popover") { showsPopover = true }
                .popover(isPresented: $showsPopover, attachmentAnchor: .point(.bottom), arrowEdge: .top) {
                    DetailsPopover(name: "Document details")
                }
            Button("Show item popover") { selected = document }
                .popover(item: $selected) { item in
                    DetailsPopover(name: item.id)
                }
            Menu("More actions") {
                Button("Duplicate") { result = "Duplicated" }
                Divider()
                Button("Move") { result = "Moved" }.disabled(true)
                Menu("Export") {
                    Button("Plain text") { result = "Exported" }
                }
            }
            Text("Document row")
                .padding(12)
                .contextMenu {
                    Button("Rename") { result = "Renamed" }
                    Button("Remove", role: .destructive) { result = "Removed" }
                }
            Button("Background taps: \(backgroundTaps)") { backgroundTaps += 1 }
            Text(result)
            Text("Cancellations: \(cancellations)")
            Text("Presented: \(alert || confirmation || showsPopover || selected != nil ? "yes" : "no")")
        }
        .padding(16)
    }
}

private struct DetailsPopover: View {
    @Environment(\.dismiss) private var dismiss
    @State private var count = 0
    let name: String

    var body: some View {
        VStack(spacing: 8) {
            Text(name)
            Button("Marks: \(count)") { count += 1 }
            Button("Close details") { dismiss() }
        }
    }
}
