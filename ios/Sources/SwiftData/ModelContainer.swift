import Foundation

public struct ModelConfiguration: Hashable, Sendable {
    public let name: String
    public var schema: Schema?
    public let isStoredInMemoryOnly: Bool
    public let allowsSave: Bool
    let storeURL: URL?

    public init(isStoredInMemoryOnly: Bool = false) {
        self.init(nil, isStoredInMemoryOnly: isStoredInMemoryOnly)
    }

    public init(
        _ name: String? = nil,
        schema: Schema? = nil,
        isStoredInMemoryOnly: Bool = false,
        allowsSave: Bool = true
    ) {
        self.init(name, schema: schema, isStoredInMemoryOnly: isStoredInMemoryOnly, allowsSave: allowsSave, storeURL: nil)
    }

    private init(_ name: String?, schema: Schema?, isStoredInMemoryOnly: Bool, allowsSave: Bool, storeURL: URL?) {
        self.name = name ?? "default"
        self.schema = schema
        self.isStoredInMemoryOnly = isStoredInMemoryOnly
        self.allowsSave = allowsSave
        self.storeURL = storeURL
    }

    public init(for types: any PersistentModel.Type..., isStoredInMemoryOnly: Bool = false) {
        self.init(schema: Schema(types), isStoredInMemoryOnly: isStoredInMemoryOnly)
    }

    public init(_ name: String? = nil, schema: Schema? = nil, url: URL, allowsSave: Bool = true) {
        self.init(name, schema: schema, isStoredInMemoryOnly: false, allowsSave: allowsSave, storeURL: url)
    }
}

struct StoredModel {
    let type: ObjectIdentifier
    var values: ModelValues
}

enum StoreError: LocalizedError {
    case unavailable
    case corrupted
    case incompatibleSchema
    case quotaExceeded
    case writerBusy
    case keyTooLong
    case encodingFailed
    case unsupported(String)
    case readOnly
    case deleted(PersistentIdentifier)

    var errorDescription: String? {
        switch self {
        case .unavailable:
            "PilotClaw SwiftData browser storage is unavailable."
        case .corrupted:
            "The PilotClaw SwiftData store is corrupted."
        case .incompatibleSchema:
            "The PilotClaw SwiftData store uses an incompatible schema or format version."
        case .quotaExceeded:
            "The PilotClaw SwiftData store exceeded its size limit or the browser storage quota."
        case .writerBusy:
            "Another preview holds the SwiftData write lock. Reopen this preview after the writer closes."
        case .keyTooLong:
            "The PilotClaw SwiftData configuration name and URL exceed the store key size limit."
        case .encodingFailed:
            "PilotClaw SwiftData could not encode the model values."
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
    private let store: PreviewStore?
    private var rows: [PersistentIdentifier: StoredModel]

    #if os(WASI)
    static let emptyPreviewContainer = ModelContainer()

    private init() {
        schema = Schema([])
        configurations = [ModelConfiguration(isStoredInMemoryOnly: true)]
        allowsSave = false
        store = nil
        rows = [:]
    }
    #endif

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
        guard configurations.count <= 1 else {
            throw StoreError.unsupported("multiple store configurations")
        }
        let configuration = configurations.first ?? ModelConfiguration()
        if let configuredSchema = configuration.schema, configuredSchema != schema {
            throw StoreError.unsupported("a configuration with a different schema from its container")
        }
        try schema.validate()
        let store = configuration.isStoredInMemoryOnly ? nil : try PreviewStore(configuration, schema: schema)
        self.schema = schema
        self.configurations = [configuration]
        self.allowsSave = configuration.allowsSave
        self.store = store
        self.rows = try store?.load() ?? [:]
    }

    public static func == (lhs: ModelContainer, rhs: ModelContainer) -> Bool {
        lhs === rhs
    }

    func snapshot() throws -> [PersistentIdentifier: StoredModel] {
        try lock.withLock {
            if let store { rows = try store.load() }
            return rows
        }
    }

    func rollbackSnapshot() -> [PersistentIdentifier: StoredModel] {
        lock.withLock {
            // Rollback is nonthrowing. If storage cannot be read, use the last
            // committed snapshot this container was able to load or save.
            if let latest = try? store?.load() { rows = latest }
            return rows
        }
    }

    func commit(_ update: (inout [PersistentIdentifier: StoredModel]) throws -> Void) throws -> [PersistentIdentifier: StoredModel] {
        try lock.withLock {
            // Other containers in this guest can save to the same configuration.
            // Merge against the latest committed snapshot while this guest owns the host lease.
            var updated = try store?.load() ?? rows
            try update(&updated)
            try store?.save(updated)
            rows = updated
            return updated
        }
    }
}
