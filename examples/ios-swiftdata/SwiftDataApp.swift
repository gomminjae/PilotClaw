import SwiftUI

@main
struct SwiftDataApp: App {
    var body: some Scene {
        WindowGroup { InventoryView() }
    }
}

private struct InventoryView: View {
    @State private var inventory: Inventory
    @State private var report: [String]

    init() {
        let inventory = try! Inventory()
        _inventory = State(initialValue: inventory)
        _report = State(initialValue: try! inventory.report())
    }

    var body: some View {
        VStack(alignment: .leading) {
            ForEach(report, id: \.self) { line in
                Text(line)
            }
            Button("Save changes") { update { try inventory.writer.save() } }
            Button("Edit pencil") { update { inventory.pencil.priority = 3 } }
            Button("Unassign pencil") { update { inventory.pencil.bin = nil } }
            Button("Delete pencil") { update { inventory.writer.delete(inventory.pencil) } }
            Button("Roll back") { update { inventory.writer.rollback() } }
        }
        .padding()
    }

    private func update(_ change: () throws -> Void) {
        do {
            try change()
            report = try inventory.report()
        } catch {
            report = ["SwiftData error: \(error.localizedDescription)"]
        }
    }
}
