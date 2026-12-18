import Foundation

public final class Schema: Hashable, Sendable {
    public struct PropertyMetadata {
        let name: String
        let keypath: AnyKeyPath
        let hasCustomMetadata: Bool

        public init(name: String, keypath: AnyKeyPath, defaultValue: Any? = nil, metadata: Any? = nil) {
            self.name = name
            self.keypath = keypath
            self.hasCustomMetadata = metadata != nil
        }
    }

    public final class Entity: Sendable {
        public let name: String

        fileprivate init(name: String) {
            self.name = name
        }
    }

    public let entities: [Entity]
    let modelTypes: [any PersistentModel.Type]
    let modelIdentifiers: Set<ObjectIdentifier>

    public init(_ types: [any PersistentModel.Type]) {
        self.modelTypes = types
        self.modelIdentifiers = Set(types.map(ObjectIdentifier.init))
        self.entities = types.map { Entity(name: String(describing: $0)) }
    }

    public var entitiesByName: [String: Entity] {
        Dictionary(entities.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public func entity<T: PersistentModel>(for type: T.Type) -> Entity? {
        guard modelIdentifiers.contains(ObjectIdentifier(type)) else { return nil }
        return entitiesByName[Self.entityName(for: type)]
    }

    public static func entityName<T: PersistentModel>(for type: T.Type) -> String {
        String(describing: type)
    }

    public static func == (lhs: Schema, rhs: Schema) -> Bool {
        lhs.modelIdentifiers == rhs.modelIdentifiers
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(modelIdentifiers)
    }

    func validate() throws {
        guard !entities.isEmpty, entitiesByName.count == entities.count else {
            throw StoreError.unsupported("an empty schema or duplicate entity names")
        }
        for model in modelTypes {
            let properties = model.schemaMetadata
            guard Set(properties.map(\.name)).count == properties.count,
                  Set(properties.map(\.keypath)).count == properties.count else {
                throw StoreError.unsupported("duplicate schema properties for \(model)")
            }
            for property in properties {
                let pathType = type(of: property.keypath)
                let valueType = pathType.valueType
                let scalarType = (valueType as? any OptionalProperty.Type)?.wrappedType ?? valueType
                guard pathType.rootType == model,
                      scalarTypes.contains(ObjectIdentifier(scalarType)), !property.hasCustomMetadata else {
                    throw StoreError.unsupported("schema property \(model).\(property.name) (\(valueType))")
                }
            }
        }
    }
}

private protocol OptionalProperty {
    static var wrappedType: Any.Type { get }
}

extension Optional: OptionalProperty {
    fileprivate static var wrappedType: Any.Type { Wrapped.self }
}

private let scalarTypes: Set<ObjectIdentifier> = Set([
    Bool.self, String.self, Int.self, Int8.self, Int16.self, Int32.self, Int64.self,
    UInt.self, UInt8.self, UInt16.self, UInt32.self, UInt64.self,
    Float.self, Double.self, Decimal.self, Date.self, UUID.self, URL.self, Data.self,
].map(ObjectIdentifier.init))
