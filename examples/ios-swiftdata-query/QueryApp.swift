import SwiftData
import SwiftUI

@Model
final class BoardItem {
    var title: String
    var archived: Bool

    init(_ title: String) {
        self.title = title
        archived = false
    }
}

@main
struct QueryApp: App {
    var body: some Scene {
        WindowGroup { Board() }
            .modelContainer(for: BoardItem.self, inMemory: true)
    }
}

private struct Board: View {
    @Environment(\.modelContext) private var modelContext
    @Query(filter: #Predicate<BoardItem> { !$0.archived }, sort: \BoardItem.title)
    private var items: [BoardItem]

    var body: some View {
        VStack(spacing: 12) {
            Text(items.isEmpty ? "No items" : items.map(\.title).joined(separator: " · "))
            Button("Add Grapes") { modelContext.insert(BoardItem("Grapes")) }
            Button("Add Apple") { modelContext.insert(BoardItem("Apple")) }
            if let first = items.first {
                Button("Archive first") { first.archived = true }
                Button("Delete first") { modelContext.delete(first) }
            }
        }
        .padding()
    }
}
