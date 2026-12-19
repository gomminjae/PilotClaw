#if os(WASI)
import PilotClawRuntime
import SwiftOpenUI

public enum ScenePhase: UInt32, Comparable, Sendable {
    case background, inactive, active

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

private struct ScenePhaseKey: EnvironmentKey {
    static var defaultValue: ScenePhase { ScenePhase(rawValue: PreviewPreferences.scenePhase) ?? .active }
}

extension EnvironmentValues {
    public var scenePhase: ScenePhase {
        get { self[ScenePhaseKey.self] }
        set { self[ScenePhaseKey.self] = newValue }
    }
}

extension View {
    public func onAppear(perform action: (() -> Void)? = nil) -> OnAppearView<Self> {
        onAppear({ action?() })
    }

    public func onDisappear(perform action: (() -> Void)? = nil) -> OnDisappearView<Self> {
        onDisappear({ action?() })
    }

    public func task<ID: Equatable>(
        id: ID,
        priority: TaskPriority = .userInitiated,
        @_inheritActorContext _ action: @escaping @isolated(any) @Sendable () async -> Void
    ) -> some View {
        KeyedTaskView(content: self, id: id, priority: priority, action: action)
    }
}

@MainActor
protocol PreviewAppearanceModifier {
    var appearanceContent: any View { get }
    var appearanceEffect: PreviewLifecycleEffect { get }
}

extension OnAppearView: PreviewAppearanceModifier {
    var appearanceContent: any View { content }
    var appearanceEffect: PreviewLifecycleEffect { .appear(action) }
}

extension OnDisappearView: PreviewAppearanceModifier {
    var appearanceContent: any View { content }
    var appearanceEffect: PreviewLifecycleEffect { .disappear(action) }
}

private struct KeyedTaskView<Content: View, ID: Equatable>: View, PreviewAppearanceModifier {
    let content: Content
    let id: ID
    let priority: TaskPriority
    let action: @isolated(any) @Sendable () async -> Void

    var appearanceContent: any View { content }
    var appearanceEffect: PreviewLifecycleEffect {
        .task(PreviewTask(key: PreviewTaskKey(id), priority: priority, action: action,
                          environment: getCurrentEnvironment()))
    }

    var body: Never { fatalError("KeyedTaskView is a primitive view") }
}

struct PreviewTaskKey {
    let value: Any
    private let equals: (Any) -> Bool

    init<ID: Equatable>(_ value: ID) {
        self.value = value
        equals = { other in (other as? ID).map { $0 == value } ?? false }
    }

    func matches(_ other: Self) -> Bool {
        equals(other.value)
    }
}

struct PreviewTask {
    let key: PreviewTaskKey
    let priority: TaskPriority
    let action: @isolated(any) @Sendable () async -> Void
    let environment: EnvironmentValues
}

enum PreviewLifecycleEffect {
    case appear(() -> Void)
    case disappear(() -> Void)
    case task(PreviewTask)
    case change(PreviewChange, EnvironmentValues)
    case receive(PreviewReceiveRequest)
}

@MainActor
struct PreviewChange {
    let value: Any
    let transition: @MainActor (Any, EnvironmentValues) -> (@MainActor () -> Void)?

    init<Value: Equatable>(_ value: Value, action: @escaping (Value, Value) -> Void) {
        self.value = value
        transition = { previous, environment in
            guard let previous = previous as? Value, previous != value else { return nil }
            return { withPreviewEnvironment(environment) { action(previous, value) } }
        }
    }
}

@MainActor
protocol PreviewChangeModifier {
    var changeContent: any View { get }
    var change: PreviewChange { get }
}

extension OnChangeView: PreviewChangeModifier {
    var changeContent: any View { content }
    var change: PreviewChange { PreviewChange(value) { _, current in action(current) } }
}

extension OnChangeTwoArgView: PreviewChangeModifier {
    var changeContent: any View { content }
    var change: PreviewChange { PreviewChange(value, action: action) }
}

@MainActor
final class PreviewLifecycle {
    private let appearance = ViewAppearanceTracker()
    private let recorder = ViewPassRecorder()
    private var activeTasks: [ViewIdentity: (key: PreviewTaskKey, handle: Task<Void, Never>)] = [:]
    private var observed: [ViewIdentity: Any] = [:]
    private var subscriptions: [ViewIdentity: any PreviewReceiveConnection] = [:]

    func update(_ effects: [(ViewPath, Any.Type, PreviewLifecycleEffect)], published: Bool) {
        recorder.beginPass()
        var taskRequests: [(ViewIdentity, PreviewTask)] = []
        var changes: [(ViewIdentity, PreviewChange, EnvironmentValues)] = []
        var receiveRequests: [(ViewIdentity, PreviewReceiveRequest)] = []
        for (path, type, effect) in effects {
            guard let identity = withViewPath(path, { recorder.record(type) }) else { continue }
            switch effect {
            case .appear(let action):
                appearance.registerAppear(action, for: identity)
            case .disappear(let action):
                appearance.registerDisappear(action, for: identity)
            case .task(let request):
                taskRequests.append((identity, request))
            case .change(let change, let environment):
                changes.append((identity, change, environment))
            case .receive(let request):
                receiveRequests.append((identity, request))
            }
        }
        let pass = recorder.endPass()
        let actions = appearance.commit(pass)
        var nextObservations: [ViewIdentity: Any] = [:]
        var changeActions: [@MainActor () -> Void] = []
        for (identity, change, environment) in changes where !pass.collisions.contains(identity) {
            nextObservations[identity] = change.value
            if let previous = observed[identity], let action = change.transition(previous, environment) {
                changeActions.append(action)
            }
        }
        observed = nextObservations

        var retainedSubscriptions: [ViewIdentity: any PreviewReceiveConnection] = [:]
        for (identity, request) in receiveRequests where !pass.collisions.contains(identity) {
            retainedSubscriptions[identity] =
                request.connect(subscriptions.removeValue(forKey: identity), published)
        }
        for subscription in subscriptions.values { subscription.cancel() }
        subscriptions = retainedSubscriptions

        var retainedTasks: [ViewIdentity: (key: PreviewTaskKey, handle: Task<Void, Never>)] = [:]
        var startingTasks: [(ViewIdentity, PreviewTask)] = []
        for (identity, request) in taskRequests where !pass.collisions.contains(identity) {
            if let current = activeTasks[identity], current.key.matches(request.key) {
                retainedTasks[identity] = current
                activeTasks.removeValue(forKey: identity)
            } else {
                startingTasks.append((identity, request))
            }
        }
        for task in activeTasks.values { task.handle.cancel() }
        activeTasks = retainedTasks

        if !actions.isEmpty || !changeActions.isEmpty {
            Task { @MainActor in
                actions.run()
                for action in changeActions { action() }
            }
        }
        for (identity, request) in startingTasks {
            let action = request.action
            let handle = withPreviewEnvironment(request.environment) {
                Task(priority: request.priority) {
                    guard !Task.isCancelled else { return }
                    await action()
                }
            }
            activeTasks[identity] = (request.key, handle)
        }
    }
}
#endif
