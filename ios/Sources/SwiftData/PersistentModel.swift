import Foundation
@_exported import Observation

@attached(member, conformances: Observable, PersistentModel, Sendable,
          names: named(_$backingData), named(persistentBackingData), named(schemaMetadata), named(init),
          named(_$observationRegistrar), named(_SwiftDataNoType), named(access), named(withMutation))
@attached(memberAttribute)
@attached(extension, conformances: Observable, PersistentModel, Sendable)
public macro Model() = #externalMacro(module: "SwiftDataMacros", type: "PersistentModelMacro")

@attached(peer)
public macro Transient() = #externalMacro(module: "SwiftDataMacros", type: "TransientPropertyMacro")

@attached(accessor, names: named(init), named(get), named(set))
@attached(peer, names: prefixed(_))
public macro _PersistedProperty() = #externalMacro(module: "SwiftDataMacros", type: "PersistedPropertyMacro")

public struct PersistentIdentifier: Hashable, Identifiable, Comparable, Sendable {
    public struct ID: Hashable, Sendable {
        fileprivate let value: UUID
    }

    public let id: ID
    public let entityName: String

    init(entityName: String) {
        self.init(entityName: entityName, uuid: UUID())
    }

    init(entityName: String, uuid: UUID) {
        self.id = ID(value: uuid)
        self.entityName = entityName
    }

    var uuid: UUID { id.value }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.id.value.uuidString < rhs.id.value.uuidString
    }
}

public protocol PersistentModel: AnyObject, Observable, Hashable, Identifiable, SendableMetatype {
    init(backingData: any BackingData<Self>)
    var persistentBackingData: any BackingData<Self> { get set }
    static var schemaMetadata: [Schema.PropertyMetadata] { get }
}

public protocol BackingData<Model>: AnyObject {
    associatedtype Model: PersistentModel

    func getValue<Value>(forKey: KeyPath<Model, Value>) -> Value
    func setValue<Value>(forKey: KeyPath<Model, Value>, to value: Value)
}

extension PersistentModel {
    public static func createBackingData() -> any BackingData<Self> {
        MemoryBackingData<Self>()
    }

    public func getValue<Value>(forKey: KeyPath<Self, Value>) -> Value {
        persistentBackingData.getValue(forKey: forKey)
    }

    public func setValue<Value>(forKey: KeyPath<Self, Value>, to value: Value) {
        persistentBackingData.setValue(forKey: forKey, to: value)
    }

    public var persistentModelID: PersistentIdentifier { memoryBackingData.identifier }
    public var id: PersistentIdentifier { persistentModelID }
    public var modelContext: ModelContext? { memoryBackingData.context }
    public var hasChanges: Bool { memoryBackingData.hasChanges }
    public var isDeleted: Bool { memoryBackingData.isDeleted }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.persistentModelID == rhs.persistentModelID
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(persistentModelID)
    }

    var memoryBackingData: MemoryBackingData<Self> {
        guard let data = persistentBackingData as? MemoryBackingData<Self> else {
            preconditionFailure("PilotClaw SwiftData only supports its in-memory backing data.")
        }
        return data
    }
}

typealias ModelValues = [AnyKeyPath: Any]

class ModelStorage {
    let identifier: PersistentIdentifier
    var values: ModelValues
    weak var context: ModelContext?
    var editedKeys: Set<AnyKeyPath> = []
    var isInserted = false
    var isDeleted = false

    var hasChanges: Bool { isInserted || isDeleted || !editedKeys.isEmpty }

    init(identifier: PersistentIdentifier, values: ModelValues) {
        self.identifier = identifier
        self.values = values
    }

    func reset() {
        editedKeys.removeAll()
        isInserted = false
        isDeleted = false
    }
}

final class MemoryBackingData<Model: PersistentModel>: ModelStorage, BackingData {
    convenience init() {
        self.init(identifier: PersistentIdentifier(entityName: Schema.entityName(for: Model.self)), values: [:])
    }

    func getValue<Value>(forKey: KeyPath<Model, Value>) -> Value {
        guard let value = values[forKey] as? Value else {
            preconditionFailure("Missing SwiftData value for \(forKey) in \(Model.self).")
        }
        return value
    }

    func setValue<Value>(forKey: KeyPath<Model, Value>, to value: Value) {
        values[forKey] = value as Any
        if context != nil {
            editedKeys.insert(forKey)
        }
    }
}
