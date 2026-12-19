import Foundation

public struct FetchDescriptor<T: PersistentModel> {
    public var predicate: Predicate<T>?
    public var sortBy: [SortDescriptor<T>]
    public var fetchLimit: Int?
    public var fetchOffset: Int?
    public var includePendingChanges = true

    public init(predicate: Predicate<T>? = nil, sortBy: [SortDescriptor<T>] = []) {
        self.predicate = predicate
        self.sortBy = sortBy
    }
}

public final class ModelContext: Equatable {
    private struct Registration {
        let model: any PersistentModel
        let storage: ModelStorage
    }

    public let container: ModelContainer
    private var registered: [PersistentIdentifier: Registration] = [:]

    public init(_ container: ModelContainer) {
        self.container = container
    }

    public static func == (lhs: ModelContext, rhs: ModelContext) -> Bool {
        lhs === rhs
    }

    public var hasChanges: Bool {
        registered.values.contains { $0.storage.hasChanges }
    }

    public func insert<T: PersistentModel>(_ model: T) {
        let data = model.memoryBackingData
        precondition(container.schema.modelIdentifiers.contains(ObjectIdentifier(type(of: model))),
                     "The model type must be registered in the SwiftData container's schema.")
        if let context = data.context {
            precondition(context === self, "A SwiftData model can belong to only one context.")
            data.isDeleted = false
            return
        }
        precondition(registered[data.identifier] == nil, "This SwiftData context already owns the model identifier.")
        data.context = self
        data.isInserted = true
        registered[data.identifier] = Registration(model: model, storage: data)
    }

    public func delete<T: PersistentModel>(_ model: T) {
        let data = model.memoryBackingData
        if data.context === self {
            data.isDeleted = true
        }
    }

    public func registeredModel<T: PersistentModel>(for identifier: PersistentIdentifier) -> T? {
        registered[identifier]?.model as? T
    }

    public func fetch<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) throws -> [T] {
        let type = ObjectIdentifier(T.self)
        guard container.schema.modelIdentifiers.contains(type) else {
            throw StoreError.unsupported("fetching \(T.self) outside the container's schema")
        }
        let rows = try container.snapshot()
        let removed = registered.filter { id, entry in
            ObjectIdentifier(Swift.type(of: entry.model)) == type && !entry.storage.hasChanges && rows[id] == nil
        }
        for id in removed.keys {
            detach(id)
        }

        var candidates: [T] = []
        for (id, row) in rows where row.type == type {
            let model = register(T.self, id: id, values: row.values)
            let data = model.memoryBackingData
            if descriptor.includePendingChanges {
                if !data.isDeleted {
                    candidates.append(model)
                }
            } else {
                // Evaluate the predicate and sort against saved fields, then return the
                // original registered instance even when it has local edits.
                let saved = data.hasChanges ? T(backingData: MemoryBackingData<T>(identifier: id, values: row.values)) : model
                candidates.append(saved)
            }
        }
        if descriptor.includePendingChanges {
            candidates.append(contentsOf: registered.values.compactMap { entry in
                guard entry.storage.isInserted, !entry.storage.isDeleted else { return nil }
                return entry.model as? T
            })
        }
        if let predicate = descriptor.predicate {
            candidates = try candidates.filter { try predicate.evaluate($0) }
        }
        if !descriptor.sortBy.isEmpty {
            candidates.sort(using: descriptor.sortBy)
        }
        let limit = descriptor.fetchLimit ?? 0
        let page = candidates.dropFirst(max(0, descriptor.fetchOffset ?? 0))
            .prefix(limit == 0 ? Int.max : max(0, limit))
        return page.map { registeredModel(for: $0.persistentModelID) ?? $0 }
    }

    public func fetchCount<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) throws -> Int {
        try fetch(descriptor).count
    }

    public func fetchIdentifiers<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) throws -> [PersistentIdentifier] {
        try fetch(descriptor).map(\.persistentModelID)
    }

    public func save() throws {
        let changes = registered.filter { $0.value.storage.hasChanges }
        guard !changes.isEmpty else { return }
        guard container.allowsSave else { throw StoreError.readOnly }

        let committed = try container.commit { rows in
            for (id, entry) in changes {
                let data = entry.storage
                if data.isDeleted {
                    rows.removeValue(forKey: id)
                } else if data.isInserted {
                    rows[id] = StoredModel(type: ObjectIdentifier(type(of: entry.model)), values: data.values)
                } else {
                    guard var row = rows[id] else { throw StoreError.deleted(id) }
                    for key in data.editedKeys {
                        row.values[key] = data.values[key]
                    }
                    rows[id] = row
                }
            }
        }
        for (id, entry) in changes {
            restore(entry, id: id, from: committed)
        }
    }

    public func rollback() {
        let changes = registered.filter { $0.value.storage.hasChanges }
        guard !changes.isEmpty else { return }
        let rows = container.rollbackSnapshot()
        for (id, entry) in changes {
            restore(entry, id: id, from: rows)
        }
    }

    private func register<T: PersistentModel>(_ type: T.Type, id: PersistentIdentifier, values: ModelValues) -> T {
        if let model: T = registeredModel(for: id) {
            let data = model.memoryBackingData
            for (key, value) in values where !data.editedKeys.contains(key) {
                data.values[key] = value
            }
            return model
        }
        let data = MemoryBackingData<T>(identifier: id, values: values)
        let model = T(backingData: data)
        data.context = self
        registered[id] = Registration(model: model, storage: data)
        return model
    }

    private func restore(_ entry: Registration, id: PersistentIdentifier, from rows: [PersistentIdentifier: StoredModel]) {
        if let saved = rows[id] {
            entry.storage.values = saved.values
            entry.storage.reset()
        } else {
            detach(id)
        }
    }

    private func detach(_ id: PersistentIdentifier) {
        if let entry = registered.removeValue(forKey: id) {
            entry.storage.reset()
            entry.storage.context = nil
        }
    }
}
