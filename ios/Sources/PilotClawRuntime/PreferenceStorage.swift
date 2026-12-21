#if os(WASI)
import Foundation

@_extern(wasm, module: "pilotclaw_preferences", name: "read")
private func readPreference(
    _ scope: UInt32, _ key: UnsafeRawPointer, _ keyLength: Int32,
    _ value: UnsafeMutableRawPointer, _ capacity: Int32
) -> Int32

@_extern(wasm, module: "pilotclaw_preferences", name: "write")
private func writePreference(
    _ scope: UInt32, _ key: UnsafeRawPointer, _ keyLength: Int32,
    _ value: UnsafeRawPointer, _ length: Int32
) -> Int32

package struct PreviewPreferenceStorage {
    package enum Scope: UInt32 {
        case application, scene
    }

    private static let keyLimit = 4 * 1024
    private static let valueLimit = 1024 * 1024
    private let scope: Scope
    private let key: Data

    package init(_ scope: Scope, key: String) {
        self.scope = scope
        // Prefix the key so an empty string remains a valid storage key.
        self.key = Data(("!" + key).utf8)
    }

    package func read() -> Data? {
        guard key.count <= Self.keyLimit else { return nil }
        let output = UnsafeMutableRawPointer.allocate(byteCount: Self.valueLimit, alignment: 1)
        defer { output.deallocate() }
        let length = key.withUnsafeBytes {
            readPreference(scope.rawValue, $0.baseAddress!, Int32($0.count), output, Int32(Self.valueLimit))
        }
        guard (1...Self.valueLimit).contains(Int(length)) else { return nil }
        return Data(bytes: output, count: Int(length))
    }

    package func write(_ value: Data) {
        guard key.count <= Self.keyLimit, (1...Self.valueLimit).contains(value.count) else { return }
        key.withUnsafeBytes { key in
            value.withUnsafeBytes {
                _ = writePreference(scope.rawValue, key.baseAddress!, Int32(key.count), $0.baseAddress!, Int32($0.count))
            }
        }
    }
}
#endif
