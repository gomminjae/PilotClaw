import Foundation

struct StoreArchive {
    private struct Entity {
        let type: ObjectIdentifier
        let properties: [String: AnyKeyPath]
    }

    private let entities: [String: Entity]
    private let signature: [String: [String: String]]

    init(_ schema: Schema) {
        entities = Dictionary(uniqueKeysWithValues: schema.modelTypes.map { model in
            let properties = Dictionary(uniqueKeysWithValues: model.schemaMetadata.map { ($0.name, $0.keypath) })
            return (Schema.entityName(for: model), Entity(type: ObjectIdentifier(model), properties: properties))
        })
        signature = entities.mapValues { entity in
            entity.properties.mapValues { String(describing: type(of: $0).valueType) }
        }
    }

    func encode(_ rows: [PersistentIdentifier: StoredModel]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN"
        )
        do {
            return try encoder.encode(Document(archive: self, rows: rows))
        } catch {
            throw StoreError.encodingFailed
        }
    }

    func decode(_ data: Data) throws -> [PersistentIdentifier: StoredModel] {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN"
        )
        do {
            return try decoder.decode(Document.self, from: data, configuration: self).rows
        } catch let error as StoreError {
            throw error
        } catch {
            throw StoreError.corrupted
        }
    }

    private struct Document: Encodable, DecodableWithConfiguration {
        static let version = 1

        enum Key: String, CodingKey { case version, schema, rows, entity, id, fields }
        struct Field: CodingKey {
            let stringValue: String
            var intValue: Int? { nil }
            init(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { return nil }
        }

        let archive: StoreArchive
        let rows: [PersistentIdentifier: StoredModel]

        init(archive: StoreArchive, rows: [PersistentIdentifier: StoredModel]) {
            self.archive = archive
            self.rows = rows
        }

        init(from decoder: any Decoder, configuration archive: StoreArchive) throws {
            let document = try decoder.container(keyedBy: Key.self)
            guard try document.decode(Int.self, forKey: .version) == Self.version,
                  try document.decode([String: [String: String]].self, forKey: .schema) == archive.signature else {
                throw StoreError.incompatibleSchema
            }
            var encodedRows = try document.nestedUnkeyedContainer(forKey: .rows)
            var rows: [PersistentIdentifier: StoredModel] = [:]
            while !encodedRows.isAtEnd {
                let row = try encodedRows.nestedContainer(keyedBy: Key.self)
                let name = try row.decode(String.self, forKey: .entity)
                let uuid = try row.decode(UUID.self, forKey: .id)
                let id = PersistentIdentifier(entityName: name, uuid: uuid)
                let fields = try row.nestedContainer(keyedBy: Field.self, forKey: .fields)
                guard let entity = archive.entities[name], rows[id] == nil,
                      Set(fields.allKeys.map(\.stringValue)) == Set(entity.properties.keys) else {
                    throw StoreError.corrupted
                }
                var values: ModelValues = [:]
                for (name, path) in entity.properties {
                    guard let valueType = type(of: path).valueType as? any Decodable.Type else {
                        throw StoreError.corrupted
                    }
                    let key = Field(stringValue: name)
                    if (valueType == Decimal.self || valueType == Decimal?.self),
                       (try? fields.decode(String.self, forKey: key)) == "NaN" {
                        values[path] = valueType == Decimal.self ? Decimal.nan as Any : Optional(Decimal.nan) as Any
                    } else {
                        values[path] = try fields.decode(valueType, forKey: key)
                    }
                }
                rows[id] = StoredModel(type: entity.type, values: values)
            }
            self.init(archive: archive, rows: rows)
        }

        func encode(to encoder: any Encoder) throws {
            var document = encoder.container(keyedBy: Key.self)
            try document.encode(Self.version, forKey: .version)
            try document.encode(archive.signature, forKey: .schema)
            var encodedRows = document.nestedUnkeyedContainer(forKey: .rows)
            for id in rows.keys.sorted() {
                guard let stored = rows[id], let entity = archive.entities[id.entityName], stored.type == entity.type else {
                    throw StoreError.encodingFailed
                }
                var row = encodedRows.nestedContainer(keyedBy: Key.self)
                try row.encode(id.entityName, forKey: .entity)
                try row.encode(id.uuid, forKey: .id)
                var fields = row.nestedContainer(keyedBy: Field.self, forKey: .fields)
                for (name, path) in entity.properties {
                    guard let value = stored.values[path] as? any Encodable else { throw StoreError.encodingFailed }
                    let key = Field(stringValue: name)
                    // Foundation's nonconforming float strategy covers Float and Double.
                    // Decimal.nan would otherwise be emitted as an invalid JSON number.
                    if let decimal = value as? Decimal, decimal.isNaN {
                        try fields.encode("NaN", forKey: key)
                    } else {
                        try fields.encode(value, forKey: key)
                    }
                }
            }
        }
    }
}
