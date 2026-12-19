#if os(WASI)
import SwiftOpenUI

@propertyWrapper
public struct Environment<Value> {
    private let resolve: (EnvironmentValues) -> Value

    public init(_ keyPath: KeyPath<EnvironmentValues, Value>) {
        resolve = { $0[keyPath: keyPath] }
    }

    public init(_ type: Value.Type) where Value: AnyObject {
        resolve = { environment in
            guard let object = environment.getObject(type) else {
                preconditionFailure("No environment object of type \(type). Use .environment(object) on an ancestor view.")
            }
            return object
        }
    }

    public var wrappedValue: Value { PreviewEnvironmentScope.read(resolve) }
}

@MainActor
private final class PreviewEnvironmentScope {
    // The task-local reference is Sendable. Its values can include
    // non-Sendable UI objects and are read only on the main actor.
    @TaskLocal nonisolated static var current: PreviewEnvironmentScope?
    private nonisolated(unsafe) let values: EnvironmentValues

    private init(_ values: EnvironmentValues) { self.values = values }

    nonisolated static func read<Value>(_ resolve: (EnvironmentValues) -> Value) -> Value {
        guard let current else { return resolve(EnvironmentValues()) }

        // SwiftOpenUI's View.body is synchronous and can be nonisolated.
        // Validate that the caller is already on the main actor before reading.
        MainActor.preconditionIsolated()
        return resolve(current.values)
    }

    static func withValue<Value>(_ values: EnvironmentValues, _ action: () throws -> Value) rethrows -> Value {
        try $current.withValue(PreviewEnvironmentScope(values), operation: action)
    }
}

@MainActor
func withPreviewEnvironment<Value>(_ environment: EnvironmentValues, _ action: () throws -> Value) rethrows -> Value {
    // SwiftOpenUI also has synchronous readers that use its original context.
    let previous = getCurrentEnvironment()
    setCurrentEnvironment(environment)
    defer { setCurrentEnvironment(previous) }
    return try PreviewEnvironmentScope.withValue(environment, action)
}
#endif
