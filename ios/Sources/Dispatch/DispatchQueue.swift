#if os(WASI)
import PilotClawRuntime

public final class DispatchSpecificKey<Value> {
    public init() {}
}

extension DispatchSpecificKey: Sendable where Value: Sendable {}

public enum DispatchPredicate: Sendable {
    case onQueue(DispatchQueue)
    case onQueueAsBarrier(DispatchQueue)
    case notOnQueue(DispatchQueue)
}

public func dispatchPrecondition(condition: @autoclosure () -> DispatchPredicate) {
    switch condition() {
    case .onQueue(let queue):
        precondition(queue.isCurrent(), "Expected dispatch queue '\(queue.label)'.")
    case .onQueueAsBarrier(let queue):
        precondition(queue.isCurrent(asBarrier: true), "Expected a barrier on dispatch queue '\(queue.label)'.")
    case .notOnQueue(let queue):
        precondition(!queue.isCurrent(), "Unexpected dispatch queue '\(queue.label)'.")
    }
}

// The WASIp1 reactor has one guest thread. Host callbacks cannot overlap or reenter it.
public final class DispatchQueue: @unchecked Sendable {
    public struct Attributes: OptionSet, Sendable {
        public let rawValue: UInt64
        public init(rawValue: UInt64) { self.rawValue = rawValue }

        public static let concurrent = Self(rawValue: 1 << 0)
        public static let initiallyInactive = Self(rawValue: 1 << 1)
    }

    public enum AutoreleaseFrequency: Sendable {
        case inherit, workItem, never
    }

    private struct Context {
        let queue: DispatchQueue
        let barrier: Bool
    }

    // Synchronous submissions nest inside their caller's context.
    private nonisolated(unsafe) static var contexts: [Context] = []

    public static let main = DispatchQueue(label: "com.apple.main-thread", qos: .userInteractive)
    private static let globals: [DispatchQoS.QoSClass: DispatchQueue] = {
        let classes: [DispatchQoS] = [.background, .utility, .default, .userInitiated, .userInteractive]
        return Dictionary(uniqueKeysWithValues: classes.map { qos in
            let queue = DispatchQueue(label: "com.apple.root.\(qos.qosClass)", qos: qos,
                                      attributes: .concurrent, isGlobal: true)
            return (qos.qosClass, queue)
        })
    }()

    public static func global(qos: DispatchQoS.QoSClass = .default) -> DispatchQueue {
        globals[qos == .unspecified ? .default : qos]!
    }

    public let label: String
    public let qos: DispatchQoS
    private let isConcurrent: Bool
    private let isGlobal: Bool
    private var target: DispatchQueue?
    private var inactiveWork: [@Sendable () -> Void]?
    private var pending = 0
    private var specifics: [ObjectIdentifier: (key: AnyObject, value: Any)] = [:]

    public convenience init(
        label: String, qos: DispatchQoS = .unspecified, attributes: Attributes = [],
        autoreleaseFrequency: AutoreleaseFrequency = .inherit, target: DispatchQueue? = nil
    ) {
        precondition(autoreleaseFrequency != .workItem, "WASI previews have no Objective-C autorelease pools.")
        self.init(label: label, qos: qos, attributes: attributes, target: target, isGlobal: false)
    }

    private init(
        label: String, qos: DispatchQoS, attributes: Attributes, target: DispatchQueue? = nil, isGlobal: Bool
    ) {
        precondition(attributes.subtracting([.concurrent, .initiallyInactive]).isEmpty,
                     "Unsupported dispatch queue attributes in a WASI preview.")
        self.label = label
        self.qos = qos
        self.target = target
        self.isGlobal = isGlobal
        isConcurrent = attributes.contains(.concurrent)
        inactiveWork = attributes.contains(.initiallyInactive) ? [] : nil
    }

    public func setTarget(queue: DispatchQueue?) {
        precondition(inactiveWork != nil, "Set the target of a WASI dispatch queue before activation.")
        precondition(queue?.targets(self) != true, "A dispatch queue cannot target itself through a cycle.")
        target = queue
    }

    public func activate() {
        guard let work = inactiveWork else { return }
        inactiveWork = nil
        for callback in work { forward(callback) }
    }

    @preconcurrency
    public func async(
        group: DispatchGroup? = nil, qos: DispatchQoS = .unspecified, flags: DispatchWorkItemFlags = [],
        execute work: @escaping @Sendable () -> Void
    ) {
        flags.validate()
        group?.enter()
        submit(flags: flags) {
            defer { group?.leave() }
            work()
        }
    }

    public func async(execute workItem: DispatchWorkItem) {
        submit(flags: workItem.flags, workItem.perform)
    }

    public func async(group: DispatchGroup, execute workItem: DispatchWorkItem) {
        async(group: group, flags: workItem.flags, execute: workItem.perform)
    }

    @preconcurrency
    public func asyncAfter(
        deadline: DispatchTime, qos: DispatchQoS = .unspecified, flags: DispatchWorkItemFlags = [],
        execute work: @escaping @Sendable () -> Void
    ) {
        flags.validate()
        guard deadline != .distantFuture else { return }
        let now = DispatchTime.now()
        if deadline <= now {
            submit(flags: flags, work)
        } else {
            let delay = Double(deadline.uptimeNanoseconds - now.uptimeNanoseconds) / 1_000_000
            schedulePreviewCallback(onMainExecutor: false, afterMilliseconds: delay) {
                self.submit(flags: flags, work)
            }
        }
    }

    public func asyncAfter(deadline: DispatchTime, execute workItem: DispatchWorkItem) {
        asyncAfter(deadline: deadline, flags: workItem.flags, execute: workItem.perform)
    }

    public func sync<T>(execute work: () throws -> T) rethrows -> T {
        try sync(flags: [], execute: work)
    }

    public func sync<T>(flags: DispatchWorkItemFlags, execute work: () throws -> T) rethrows -> T {
        flags.validate()
        if let queue = blockingSyncQueue {
            fatalError("DispatchQueue.sync would block the WASI preview on '\(queue.label)'.")
        }
        return try runSynchronously(flags: flags, work)
    }

    package func runSynchronouslyIfAvailable(_ work: () -> Void) -> Bool {
        guard blockingSyncQueue == nil else { return false }
        runSynchronously(flags: [], work)
        return true
    }

    private var blockingSyncQueue: DispatchQueue? {
        var queue: DispatchQueue? = self
        while let current = queue {
            guard current !== Self.main, current.inactiveWork == nil,
                  current.isGlobal || (current.pending == 0 && !current.isCurrent())
            else { return current }
            queue = current.target
        }
        return nil
    }

    private func runSynchronously<T>(flags: DispatchWorkItemFlags, _ work: () throws -> T) rethrows -> T {
        pending += 1
        defer { pending -= 1 }
        return try withContext(flags: flags, work)
    }

    public func sync(execute workItem: DispatchWorkItem) {
        sync(flags: workItem.flags, execute: workItem.perform)
    }

    @preconcurrency
    public func setSpecific<T: Sendable>(key: DispatchSpecificKey<T>, value: T?) {
        precondition(!isGlobal, "Global dispatch queues cannot store queue-specific values.")
        let id = ObjectIdentifier(key)
        let previous = specifics.removeValue(forKey: id)
        if let value { specifics[id] = (key, value) }
        // A value's destructor may call back into Dispatch.
        withExtendedLifetime(previous) {}
    }

    @preconcurrency
    public func getSpecific<T: Sendable>(key: DispatchSpecificKey<T>) -> T? {
        specifics[ObjectIdentifier(key)]?.value as? T
    }

    @preconcurrency
    public static func getSpecific<T: Sendable>(key: DispatchSpecificKey<T>) -> T? {
        var queue = contexts.last?.queue ?? (isOnPreviewMainExecutor() ? main : nil)
        while let current = queue {
            if let value = current.getSpecific(key: key) { return value }
            queue = current.target
        }
        return nil
    }

    private func targets(_ queue: DispatchQueue) -> Bool {
        var entry: DispatchQueue? = self
        while let current = entry {
            if current === queue { return true }
            entry = current.target
        }
        return false
    }

    fileprivate func isCurrent(asBarrier: Bool = false) -> Bool {
        if self === Self.main && isOnPreviewMainExecutor() { return true }
        return Self.contexts.contains { context in
            guard context.queue.targets(self) else { return false }
            return !asBarrier || !isConcurrent || (context.queue === self && context.barrier && !isGlobal)
        }
    }

    private func withContext<T>(flags: DispatchWorkItemFlags, _ work: () throws -> T) rethrows -> T {
        Self.contexts.append(Context(queue: self, barrier: flags.contains(.barrier)))
        defer { Self.contexts.removeLast() }
        return try work()
    }

    private func submit(flags: DispatchWorkItemFlags, _ work: @escaping @Sendable () -> Void) {
        receive { self.withContext(flags: flags, work) }
    }

    private func receive(_ work: @escaping @Sendable () -> Void) {
        pending += 1
        if inactiveWork != nil {
            inactiveWork?.append(work)
        } else {
            forward(work)
        }
    }

    private func forward(_ work: @escaping @Sendable () -> Void) {
        let callback: @Sendable () -> Void = {
            defer { self.pending -= 1 }
            work()
        }
        if let target {
            target.receive(callback)
        } else {
            // The host's ready list is FIFO, including work forwarded to a shared root.
            schedulePreviewCallback(onMainExecutor: self === Self.main, callback)
        }
    }
}

public struct DispatchQoS: Equatable, Sendable {
    public enum QoSClass: Sendable {
        case background, utility, `default`, userInitiated, userInteractive, unspecified
    }

    public let qosClass: QoSClass
    public let relativePriority: Int

    public init(qosClass: QoSClass, relativePriority: Int) {
        precondition((-15...0).contains(relativePriority), "Dispatch relative priority must be between -15 and 0.")
        self.qosClass = qosClass
        self.relativePriority = relativePriority
    }

    public static let background = Self(qosClass: .background, relativePriority: 0)
    public static let utility = Self(qosClass: .utility, relativePriority: 0)
    public static let `default` = Self(qosClass: .default, relativePriority: 0)
    public static let userInitiated = Self(qosClass: .userInitiated, relativePriority: 0)
    public static let userInteractive = Self(qosClass: .userInteractive, relativePriority: 0)
    public static let unspecified = Self(qosClass: .unspecified, relativePriority: 0)
}

public struct DispatchWorkItemFlags: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }

    public static let barrier = Self(rawValue: 1 << 0)
    public static let noQoS = Self(rawValue: 1 << 3)
    public static let inheritQoS = Self(rawValue: 1 << 4)
    public static let enforceQoS = Self(rawValue: 1 << 5)

    func validate() {
        precondition(subtracting([.barrier, .noQoS, .inheritQoS, .enforceQoS]).isEmpty,
                     "Unsupported dispatch work item flags in a WASI preview.")
    }
}
#endif
