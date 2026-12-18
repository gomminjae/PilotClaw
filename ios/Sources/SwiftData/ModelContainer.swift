import Foundation

public struct ModelConfiguration: Hashable, Sendable {
    public let name: String
    public var schema: Schema?
    public let isStoredInMemoryOnly: Bool
    public let allowsSave: Bool

    public init(isStoredInMemoryOnly: Bool = false) {
        self.init(nil, isStoredInMemoryOnly: isStoredInMemoryOnly)
    }

    public init(
        _ name: String? = nil,
        schema: Schema? = nil,
        isStoredInMemoryOnly: Bool = false,
        allowsSave: Bool = true
    ) {
        self.name = name ?? "default"
        self.schema = schema
        self.isStoredInMemoryOnly = isStoredInMemoryOnly
        self.allowsSave = allowsSave
    }

    public init(for types: any PersistentModel.Type..., isStoredInMemoryOnly: Bool = false) {
        self.init(schema: Schema(types), isStoredInMemoryOnly: isStoredInMemoryOnly)
    }

    public init(_ name: String? = nil, schema: Schema? = nil, url: URL, allowsSave: Bool = true) {
        self.init(name, schema: schema, allowsSave: allowsSave)
    }
}

struct StoredModel {
    let type: ObjectIdentifier
    var values: ModelValues
}

enum MemoryStoreError: LocalizedError {
    case diskStorage
    case unsupported(String)
    case readOnly
    case deleted(PersistentIdentifier)

    var errorDescription: String? {
        switch self {
        case .diskStorage:
            "PilotClaw SwiftData supports in-memory storage only. Use ModelConfiguration(isStoredInMemoryOnly: true)."
        case .unsupported(let feature):
            "PilotClaw SwiftData does not support \(feature)."
        case .readOnly:
            "This SwiftData configuration does not allow saving."
        case .deleted(let identifier):
            "The \(identifier.entityName) model was deleted by another context."
        }
    }
}

public final class ModelContainer: Equatable, @unchecked Sendable {
    public let schema: Schema
    public let configurations: Set<ModelConfiguration>
    let allowsSave: Bool

    // The lock protects committed snapshots. Schema validation restricts the erased
    // field values in those snapshots to value types and their optionals.
    private let lock = NSLock()
    private var rows: [PersistentIdentifier: StoredModel] = [:]

    public convenience init(
        for types: any PersistentModel.Type...,
        configurations: ModelConfiguration...
    ) throws {
        try self.init(for: Schema(types), configurations: configurations)
    }

    public convenience init(for schema: Schema, configurations: ModelConfiguration...) throws {
        try self.init(for: schema, configurations: configurations)
    }

    public init(for schema: Schema, configurations: [ModelConfiguration]) throws {
        guard !configurations.isEmpty, configurations.allSatisfy(\.isStoredInMemoryOnly) else {
            throw MemoryStoreError.diskStorage
        }
        guard configurations.count == 1, let configuration = configurations.first else {
            throw MemoryStoreError.unsupported("multiple store configurations")
        }
        if let configuredSchema = configuration.schema, configuredSchema != schema {
            throw MemoryStoreError.unsupported("a configuration with a different schema from its container")
        }
        try schema.validate()
        self.schema = schema
        self.configurations = Set(configurations)
        self.allowsSave = configuration.allowsSave
    }

    public static func == (lhs: ModelContainer, rhs: ModelContainer) -> Bool {
        lhs === rhs
    }

    func snapshot() -> [PersistentIdentifier: StoredModel] {
        lock.withLock { rows }
    }

    func commit(_ update: (inout [PersistentIdentifier: StoredModel]) throws -> Void) throws -> [PersistentIdentifier: StoredModel] {
        try lock.withLock {
            var updated = rows
            try update(&updated)
            rows = updated
            return updated
        }
    }
}
