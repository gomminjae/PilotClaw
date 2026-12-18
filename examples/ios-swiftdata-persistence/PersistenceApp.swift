import Foundation
import SwiftData
import SwiftUI

@Model
final class PreviewRecord {
    var title = "Pencil"
    var note: String? = "Bin A"
    var flag = true
    var int = Int.min
    var int8 = Int8.min
    var int16 = Int16.min
    var int32 = Int32.min
    var int64 = Int64.min
    var uint = UInt.max
    var uint8 = UInt8.max
    var uint16 = UInt16.max
    var uint32 = UInt32.max
    var uint64: UInt64? = UInt64.max
    var float = Float.nan
    var double = -Double.infinity
    var decimal = Decimal(string: "123.456789")!
    var missingDecimal: Decimal? = Decimal.nan
    var date = Date(timeIntervalSince1970: 1_000.25)
    var uuid = UUID(uuidString: "ABCDEF12-3456-7890-ABCD-EF1234567890")!
    var url = URL(string: "https://example.invalid/pencils")!
    var data = Data([0, 127, 255])
    @Transient var selection = false

    init() {}

    var fixtureValuesMatch: Bool {
        flag && int == Int.min && int8 == Int8.min && int16 == Int16.min &&
        int32 == Int32.min && int64 == Int64.min && uint == UInt.max &&
        uint8 == UInt8.max && uint16 == UInt16.max && uint32 == UInt32.max && uint64 == UInt64.max &&
        float.isNaN && double == -Double.infinity && decimal == Decimal(string: "123.456789") &&
        missingDecimal?.isNaN == true &&
        date == Date(timeIntervalSince1970: 1_000.25) && uuid.uuidString == "ABCDEF12-3456-7890-ABCD-EF1234567890" &&
        url.absoluteString == "https://example.invalid/pencils" && data == Data([0, 127, 255])
    }
}

@Model
final class StoreMarker {
    var title: String

    init(_ title: String) { self.title = title }
}

private final class PersistenceSample {
    let primary = Result { ModelContext(try ModelContainer(for: PreviewRecord.self)) }
    let urlReader = Result {
        let alias = ModelConfiguration("Alias", url: URL(fileURLWithPath: "/Fixtures/First.store"))
        return ModelContext(try ModelContainer(for: StoreMarker.self, configurations: alias))
    }
    let configurations = [
        ModelConfiguration("../default [\"other\"] 🖉"),
        ModelConfiguration("Named", url: URL(fileURLWithPath: "/Fixtures/First.store")),
        ModelConfiguration("Named", url: URL(fileURLWithPath: "/Fixtures/Second.store")),
    ]

    func markStores() throws {
        for (index, configuration) in configurations.enumerated() {
            let context = ModelContext(try ModelContainer(for: StoreMarker.self, configurations: configuration))
            context.insert(StoreMarker("Marker \(index + 1)"))
            try context.save()
        }
    }

    func merge() throws {
        let context = try primary.get()
        guard let record = try context.fetch(FetchDescriptor<PreviewRecord>()).first else { return }
        let other = ModelContext(try ModelContainer(for: PreviewRecord.self))
        guard let otherRecord = try other.fetch(FetchDescriptor<PreviewRecord>()).first else { return }
        record.title = "Colored pencil"
        otherRecord.note = nil
        try other.save()
        try context.save()
    }

    func report() throws -> [String] {
        let context = try primary.get()
        let reader = ModelContext(context.container)
        let record = try reader.fetch(FetchDescriptor<PreviewRecord>()).first
        let stores = try configurations.map { configuration in
            let context = ModelContext(try ModelContainer(for: StoreMarker.self, configurations: configuration))
            return try context.fetch(FetchDescriptor<StoreMarker>(sortBy: [SortDescriptor(\.title)]))
                .map(\.title).joined(separator: ", ")
        }
        return [
            "Saved: \(record.map { $0.title.count < 100 ? $0.title : "large record" } ?? "empty")",
            "Note: \(record?.note ?? "nil")",
            "ID: \(record.map { String(describing: $0.persistentModelID.id) } ?? "none")",
            "Values: \(record?.fixtureValuesMatch ?? false)",
            "Transient: \(record?.selection ?? false)",
            "Pending: \(context.hasChanges)",
            "Stores: \(stores.joined(separator: " / "))",
            "Existing URL reader: \(try urlReader.get().fetchCount(FetchDescriptor<StoreMarker>()))",
        ]
    }
}

@main
struct PersistenceApp: App {
    var body: some Scene {
        WindowGroup { PersistenceView() }
    }
}

private struct PersistenceView: View {
    @State private var sample: PersistenceSample
    @State private var report: [String]
    @State private var status = "Ready"

    init() {
        let sample = PersistenceSample()
        _sample = State(initialValue: sample)
        do {
            _report = State(initialValue: try sample.report())
        } catch {
            _report = State(initialValue: ["Open failed: \(error.localizedDescription)"])
        }
    }

    var body: some View {
        VStack(alignment: .leading) {
            ForEach(report, id: \.self) { line in Text(line) }
            Text(status)
            Button("Insert pencil") {
                update { context in
                    let record = PreviewRecord()
                    record.selection = true
                    context.insert(record)
                    try context.save()
                }
            }
            Button("Update pencil") {
                changeRecord {
                    $0.title = "Blue pencil"
                    $0.note = nil
                }
            }
            Button("Merge edits") { update { _ in try sample.merge() } }
            Button("Delete pencil") {
                update { context in
                    if let record = try context.fetch(FetchDescriptor<PreviewRecord>()).first {
                        context.delete(record)
                        try context.save()
                    }
                }
            }
            Button("Grow record") { changeRecord { $0.title = String(repeating: "🖉", count: 16_384) } }
            Button("Oversize record") { changeRecord { $0.title = String(repeating: "x", count: 1_048_576) } }
            Button("Roll back") { update { $0.rollback() } }
            Button("Fetch rows") { update { _ = try $0.fetchCount(FetchDescriptor<PreviewRecord>()) } }
            Button("Mark other stores") { update { _ in try sample.markStores() } }
        }
        .padding()
    }

    private func changeRecord(_ edit: (PreviewRecord) -> Void) {
        update { context in
            if let record = try context.fetch(FetchDescriptor<PreviewRecord>()).first {
                edit(record)
                try context.save()
            }
        }
    }

    private func update(_ action: (ModelContext) throws -> Void) {
        do {
            try action(sample.primary.get())
            status = "Done"
        } catch {
            status = "SwiftData error: \(error.localizedDescription)"
        }
        if let current = try? sample.report() { report = current }
    }
}
