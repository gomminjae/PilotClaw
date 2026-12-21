#if os(WASI)
import Foundation
import PilotClawRuntime
import SwiftOpenUI

private struct StoredPreference<Value> {
    let defaultValue: Value
    let storage: PreviewPreferenceStorage
    let encode: (Value) -> Data?
    let decode: (Data) -> Value?

    init<Stored: Codable>(
        _ defaultValue: Value, key: String, scope: PreviewPreferenceStorage.Scope,
        encodedAs: @escaping (Value) -> Stored, decodedAs: @escaping (Stored) -> Value?
    ) {
        self.defaultValue = defaultValue
        storage = PreviewPreferenceStorage(scope, key: key)
        encode = { try? JSONEncoder().encode(encodedAs($0)) }
        decode = { data in
            guard let value = try? JSONDecoder().decode(Stored.self, from: data) else { return nil }
            return decodedAs(value)
        }
    }

    var value: Value {
        get { storage.read().flatMap(decode) ?? defaultValue }
        nonmutating set {
            guard let data = encode(newValue) else { return }
            storage.write(data)
        }
    }

    var binding: Binding<Value> {
        Binding(get: { value }, set: { value = $0 })
    }
}

@propertyWrapper
public struct AppStorage<Value> {
    private let preference: StoredPreference<Value>

    @_disfavoredOverload
    public init(wrappedValue: Value, _ key: String) where Value: Codable {
        preference = StoredPreference(wrappedValue, key: key, scope: .application, encodedAs: { $0 }, decodedAs: { $0 })
    }

    public init(wrappedValue: Value, _ key: String) where Value: RawRepresentable, Value.RawValue: Codable {
        preference = StoredPreference(wrappedValue, key: key, scope: .application,
                                      encodedAs: \.rawValue, decodedAs: Value.init(rawValue:))
    }

    public init<Stored: Codable>(_ key: String) where Value == Stored? {
        self.init(wrappedValue: nil, key)
    }

    public var wrappedValue: Value {
        get { preference.value }
        nonmutating set { preference.value = newValue }
    }

    public var projectedValue: Binding<Value> { preference.binding }
}

@propertyWrapper
public struct SceneStorage<Value> {
    private let preference: StoredPreference<Value>

    @_disfavoredOverload
    public init(wrappedValue: Value, _ key: String) where Value: Codable {
        preference = StoredPreference(wrappedValue, key: key, scope: .scene, encodedAs: { $0 }, decodedAs: { $0 })
    }

    public init(wrappedValue: Value, _ key: String) where Value: RawRepresentable, Value.RawValue: Codable {
        preference = StoredPreference(wrappedValue, key: key, scope: .scene,
                                      encodedAs: \.rawValue, decodedAs: Value.init(rawValue:))
    }

    public init<Stored: Codable>(_ key: String) where Value == Stored? {
        self.init(wrappedValue: nil, key)
    }

    public var wrappedValue: Value {
        get { preference.value }
        nonmutating set { preference.value = newValue }
    }

    public var projectedValue: Binding<Value> { preference.binding }
}
#endif
