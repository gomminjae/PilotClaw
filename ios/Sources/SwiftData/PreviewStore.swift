import Foundation

#if os(WASI)
@_extern(wasm, module: "pilotclaw_store", name: "read")
private func readStore(_ key: UnsafeRawPointer, _ keyLength: Int32, _ output: UnsafeMutableRawPointer, _ capacity: Int32) -> Int32

@_extern(wasm, module: "pilotclaw_store", name: "write")
private func writeStore(_ key: UnsafeRawPointer, _ keyLength: Int32, _ input: UnsafeRawPointer, _ length: Int32) -> Int32
#endif

struct PreviewStore {
    // Keep these limits and the result codes in sync with web/swiftdata-store.mjs.
    private static let keyLimit = 4 * 1024
    private static let storeLimit = 1024 * 1024

    private struct Key: Encodable {
        enum Kind: String, Encodable { case name, url }
        let kind: Kind
        let value: String
    }

    private let key: Data
    private let archive: StoreArchive

    init(_ configuration: ModelConfiguration, schema: Schema) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let selector: Key
        if let url = configuration.storeURL {
            selector = Key(kind: .url, value: url.absoluteURL.standardized.absoluteString)
        } else {
            selector = Key(kind: .name, value: configuration.name.precomposedStringWithCanonicalMapping)
        }
        key = try encoder.encode(selector)
        guard key.count <= Self.keyLimit else { throw StoreError.keyTooLong }
        archive = StoreArchive(schema)
    }

    func load() throws -> [PersistentIdentifier: StoredModel] {
        #if os(WASI)
        let output = UnsafeMutableRawPointer.allocate(byteCount: Self.storeLimit, alignment: 1)
        defer { output.deallocate() }
        let count = key.withUnsafeBytes { input in
            readStore(input.baseAddress!, Int32(input.count), output, Int32(Self.storeLimit))
        }
        if count == 0 { return [:] } // No saved store yet.
        if count < 0 { throw Self.error(for: count) }
        guard count <= Self.storeLimit else { throw StoreError.corrupted }
        return try archive.decode(Data(bytes: output, count: Int(count)))
        #else
        throw StoreError.unavailable
        #endif
    }

    func save(_ rows: [PersistentIdentifier: StoredModel]) throws {
        #if os(WASI)
        let data = try archive.encode(rows)
        guard data.count <= Self.storeLimit else { throw StoreError.quotaExceeded }
        let status = key.withUnsafeBytes { key in
            data.withUnsafeBytes { input in
                writeStore(key.baseAddress!, Int32(key.count), input.baseAddress!, Int32(input.count))
            }
        }
        guard status == 0 else { throw Self.error(for: status) }
        #else
        throw StoreError.unavailable
        #endif
    }

    private static func error(for result: Int32) -> StoreError {
        switch result {
        case -2: .corrupted
        case -3: .quotaExceeded
        case -4: .writerBusy
        default: .unavailable
        }
    }
}
