#if os(WASI)
import Combine
import SwiftOpenUI

@propertyWrapper
public struct StateObject<ObjectType: Combine.ObservableObject>: AnyStateStorageProvider {
    private let storage: StateObjectStorage<ObjectType>

    public init(wrappedValue: @autoclosure @escaping () -> ObjectType) {
        storage = StateObjectStorage(wrappedValue)
    }

    public var wrappedValue: ObjectType { storage.object }
    public var projectedValue: Bindable<ObjectType> { Bindable(wrappedValue: wrappedValue) }
    public var anyStorage: AnyStateStorage { storage }
}

private final class StateObjectStorage<ObjectType: Combine.ObservableObject>: AnyStateStorage {
    private var factory: (() -> ObjectType)?
    private var value: ObjectType?
    weak var host: AnyViewHost?

    init(_ factory: @escaping () -> ObjectType) { self.factory = factory }

    var object: ObjectType {
        if let value { return value }
        guard let factory else { preconditionFailure("StateObject storage has no object or initializer.") }
        let object = factory()
        value = object
        self.factory = nil
        return object
    }

    func restoreValue(from other: AnyStateStorage) {
        guard let previous = other as? StateObjectStorage<ObjectType>, let value = previous.value else { return }
        self.value = value
        factory = nil
    }
}

@propertyWrapper
public struct ObservedObject<ObjectType: Combine.ObservableObject> {
    public var wrappedValue: ObjectType

    public init(wrappedValue: ObjectType) { self.wrappedValue = wrappedValue }

    public var projectedValue: Bindable<ObjectType> { Bindable(wrappedValue: wrappedValue) }
}

@propertyWrapper
public struct EnvironmentObject<ObjectType: Combine.ObservableObject>: AnyStateStorageProvider {
    private let storage = EnvironmentObjectStorage<ObjectType>()

    public init() {}

    public var anyStorage: AnyStateStorage {
        storage.value = getCurrentEnvironment()[ObjectKey<ObjectType>.self]
        return storage
    }

    public var wrappedValue: ObjectType {
        guard let object = storage.value else {
            preconditionFailure("No environment object of type \(ObjectType.self).")
        }
        return object
    }

    public var projectedValue: Bindable<ObjectType> { Bindable(wrappedValue: wrappedValue) }
}

private final class EnvironmentObjectStorage<ObjectType: Combine.ObservableObject>: AnyStateStorage {
    var value: ObjectType?
    weak var host: AnyViewHost?

    func restoreValue(from other: AnyStateStorage) {}
}

private struct ObjectKey<ObjectType: Combine.ObservableObject>: EnvironmentKey {
    static var defaultValue: ObjectType? { nil }
}

extension EnvironmentValues {
    func settingObject<ObjectType: Combine.ObservableObject>(_ object: ObjectType) -> Self {
        var environment = self
        environment[ObjectKey<ObjectType>.self] = object
        return environment
    }
}

extension View {
    public func environmentObject<ObjectType: Combine.ObservableObject>(_ object: ObjectType) -> some View {
        EnvironmentObjectView(content: self, object: object)
    }
}

private struct EnvironmentObjectView<Content: View, ObjectType: Combine.ObservableObject>: View, PreviewEnvironmentModifier {
    let content: Content
    let object: ObjectType

    var environmentContent: any View { content }

    func applying(to environment: EnvironmentValues) -> EnvironmentValues {
        environment.settingObject(object)
    }

    var body: Never { fatalError("EnvironmentObjectView is a primitive view.") }
}
#endif
