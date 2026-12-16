#if os(WASI)
import SwiftOpenUI

@propertyWrapper
public struct State<Value>: AnyStateStorageProvider {
    private let state: PreviewStateStorage<Value>

    public init(wrappedValue: Value) {
        state = PreviewStateStorage(wrappedValue)
    }

    public init(initialValue: Value) {
        self.init(wrappedValue: initialValue)
    }

    public var wrappedValue: Value {
        get { state.storage.value }
        nonmutating set { state.storage.setValue(newValue) }
    }

    public var projectedValue: Binding<Value> {
        Binding(get: { wrappedValue }, set: { wrappedValue = $0 })
    }

    public var anyStorage: AnyStateStorage { state }
}

private final class PreviewStateStorage<Value>: AnyStateStorage {
    var storage: StateStorage<Value>

    init(_ value: Value) {
        storage = StateStorage(value)
    }

    var host: AnyViewHost? {
        get { storage.host }
        set { storage.host = newValue }
    }

    func restoreValue(from other: AnyStateStorage) {
        guard let previous = other as? PreviewStateStorage<Value> else { return }
        // A suspended action can still hold the wrapper from the previous render.
        storage = previous.storage
    }
}
#endif
