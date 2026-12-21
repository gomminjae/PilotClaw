#if os(WASI)
import Foundation
import SwiftUI

private struct ModelContextKey: EnvironmentKey {
    static var defaultValue: ModelContext? { nil }
}

extension EnvironmentValues {
    fileprivate var configuredModelContext: ModelContext? {
        get { self[ModelContextKey.self] }
        set { self[ModelContextKey.self] = newValue }
    }

    public var modelContext: ModelContext {
        get { configuredModelContext ?? ModelContext(.emptyPreviewContainer) }
        set { configuredModelContext = newValue }
    }
}

extension View {
    public func modelContext(_ context: ModelContext) -> some View {
        environment(\.configuredModelContext, context)
    }

    @MainActor
    public func modelContainer(_ container: ModelContainer) -> some View {
        ModelContextHost(content: self, makeContext: { ModelContext(container) })
            .id(ObjectIdentifier(container))
    }

    @MainActor
    public func modelContainer(for type: any PersistentModel.Type, inMemory: Bool = false) -> some View {
        ModelContextHost(content: self) {
            let configuration = ModelConfiguration(isStoredInMemoryOnly: inMemory)
            return ModelContext(try ModelContainer(for: type, configurations: configuration))
        }
        .id(ObjectIdentifier(type))
        .id(inMemory)
    }
}

@MainActor
private func queryWindow<Content: View>(_ title: String, @ViewBuilder content: @MainActor () -> Content) -> WindowGroup<Content> {
    WindowGroup(title, content: content)
}

extension WindowGroup {
    public func modelContainer(_ container: ModelContainer) -> some Scene {
        queryWindow(title) { content.modelContainer(container) }
    }

    public func modelContainer(for type: any PersistentModel.Type, inMemory: Bool = false) -> some Scene {
        queryWindow(title) { content.modelContainer(for: type, inMemory: inMemory) }
    }
}

private struct ModelContextHost<Content: View>: View {
    let content: Content
    let makeContext: @MainActor () throws -> ModelContext
    @State private var setup = Setup()

    private final class Setup {
        private var result: Result<ModelContext, any Error>?

        func resolve(_ makeContext: () throws -> ModelContext) -> Result<ModelContext, any Error> {
            if let result { return result }
            let result = Result(catching: makeContext)
            self.result = result
            return result
        }
    }

    init(content: Content, makeContext: @escaping @MainActor () throws -> ModelContext) {
        self.content = content
        self.makeContext = makeContext
    }

    var body: some View {
        switch setup.resolve(makeContext) {
        case .success(let context):
            content.modelContext(context)
        case .failure(let error):
            Text(error.localizedDescription)
        }
    }
}

@propertyWrapper
public struct Query<Element: PersistentModel, Result>: AnyStateStorageProvider {
    @Environment(\.configuredModelContext) private var configuredContext
    @State private var snapshot = Snapshot()
    private let descriptor: FetchDescriptor<Element>
    private let makeResult: ([Element]) -> Result

    private final class Snapshot {
        weak var context: ModelContext?
        var values: [Element] = []
        var error: (any Error)?
    }

    private init(descriptor: FetchDescriptor<Element>, makeResult: @escaping ([Element]) -> Result) {
        self.descriptor = descriptor
        self.makeResult = makeResult
    }

    public var anyStorage: AnyStateStorage { _snapshot.anyStorage }

    public var modelContext: ModelContext {
        guard let context = configuredContext else {
            preconditionFailure("Use .modelContainer(_:) to run this SwiftData query.")
        }
        return context
    }

    public var wrappedValue: Result {
        guard let context = configuredContext else {
            snapshot.context = nil
            snapshot.values = []
            snapshot.error = StoreError.unsupported("querying without a model container")
            return makeResult([])
        }
        if snapshot.context !== context {
            snapshot.context = context
            snapshot.values = []
        }
        do {
            snapshot.values = try context.fetch(descriptor)
            snapshot.error = nil
        } catch {
            snapshot.error = error
        }
        return makeResult(snapshot.values)
    }

    public var fetchError: (any Error)? { snapshot.error }
}

extension Query where Result == [Element] {
    public init(_ descriptor: FetchDescriptor<Element>) {
        self.init(descriptor: descriptor, makeResult: { $0 })
    }

    public init(filter: Predicate<Element>? = nil, sort: [SortDescriptor<Element>] = []) {
        self.init(FetchDescriptor(predicate: filter, sortBy: sort))
    }

    public init<Value: Comparable>(
        filter: Predicate<Element>? = nil, sort: KeyPath<Element, Value> & Sendable,
        order: SortOrder = .forward
    ) {
        self.init(filter: filter, sort: [SortDescriptor(sort, order: order)])
    }

    public init<Value: Comparable>(
        filter: Predicate<Element>? = nil, sort: KeyPath<Element, Value?> & Sendable,
        order: SortOrder = .forward
    ) {
        self.init(filter: filter, sort: [SortDescriptor(sort, order: order)])
    }
}
#endif
