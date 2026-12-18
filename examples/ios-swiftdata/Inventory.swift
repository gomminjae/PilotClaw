import Foundation
import SwiftData

@Model
public final class Supply {
    public var title: String
    public var priority: Int
    public var bin: String?
    @Transient public var isSelected = false

    public init(_ title: String, priority: Int = 0, bin: String? = nil) {
        self.title = title
        self.priority = priority
        self.bin = bin
    }
}

@Model
public final class Shelf {
    public var title: String

    public init(_ title: String) {
        self.title = title
    }
}

final class Inventory {
    let schema = Schema([Supply.self, Shelf.self])
    let writer: ModelContext
    let reader: ModelContext
    let isolated: ModelContext
    let pencil = Supply("Pencil", priority: 2, bin: "A")

    init() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: configuration)
        writer = ModelContext(container)
        reader = ModelContext(container)
        isolated = ModelContext(try ModelContainer(for: schema, configurations: configuration))
        writer.insert(pencil)
        writer.insert(Supply("Paper", priority: 2, bin: "A"))
        writer.insert(Supply("Ink", priority: 5, bin: "B"))
        writer.insert(Supply("Eraser"))
        writer.insert(Shelf("Back room"))
    }

    func binA(in context: ModelContext, includePending: Bool = true) throws -> [Supply] {
        let bin = "A"
        var descriptor = FetchDescriptor<Supply>(
            predicate: #Predicate { $0.bin == bin },
            sortBy: [SortDescriptor(\.priority, order: .reverse), SortDescriptor(\.title)]
        )
        descriptor.includePendingChanges = includePending
        descriptor.fetchLimit = 0
        return try context.fetch(descriptor)
    }

    func unassigned() throws -> [Supply] {
        try writer.fetch(FetchDescriptor<Supply>(
            predicate: #Predicate { $0.bin == nil }, sortBy: [SortDescriptor(\.title)]
        ))
    }

    func report() throws -> [String] {
        let pending = try binA(in: writer)
        let freshReader = ModelContext(reader.container)
        let pencilInWriter = pending.first { $0.persistentModelID == pencil.persistentModelID }
        let pencilInReader = try binA(in: freshReader).first { $0.persistentModelID == pencil.persistentModelID }
        let names = schema.entities.map(\.name).sorted().joined(separator: ", ")
        return [
            "Schema: \(names)",
            "Pending: \(titles(pending))",
            "Saved: \(titles(try binA(in: freshReader)))",
            "Isolated: \(titles(try binA(in: isolated)))",
            "Unassigned: \(titles(try unassigned()))",
            "Changes: \(writer.hasChanges)",
            "Writer identity: \(pencilInWriter === pencil)",
            "Separate reader: \(pencilInReader.map { $0 !== pencil } ?? false)",
        ]
    }

    private func titles(_ supplies: [Supply]) -> String {
        supplies.isEmpty ? "empty" : supplies.map(\.title).joined(separator: ", ")
    }
}
