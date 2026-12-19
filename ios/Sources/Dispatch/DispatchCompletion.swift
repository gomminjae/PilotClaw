#if os(WASI)
public enum DispatchTimeoutResult: Sendable {
    case success
    case timedOut

    fileprivate static func poll(_ timeout: DispatchTime, operation: String) -> DispatchTimeoutResult {
        guard timeout <= .now() else { fatalError("\(operation) would block the WASI preview.") }
        return .timedOut
    }
}

// Completion state is confined to the WASIp1 guest thread, just like queue state.
public final class DispatchSemaphore: @unchecked Sendable {
    private var value: Int

    public init(value: Int) {
        precondition(value >= 0, "A dispatch semaphore needs a nonnegative initial count.")
        self.value = value
    }

    @discardableResult
    public func signal() -> Int {
        value += 1
        return 0 // A WASI preview never parks a waiter.
    }

    @available(*, noasync, message: "Wait from synchronous code only.")
    public func wait() {
        _ = wait(timeout: .distantFuture)
    }

    @available(*, noasync, message: "Wait from synchronous code only.")
    public func wait(timeout: DispatchTime) -> DispatchTimeoutResult {
        guard value > 0 else { return .poll(timeout, operation: "DispatchSemaphore.wait") }
        value -= 1
        return .success
    }
}

public final class DispatchGroup: @unchecked Sendable {
    private var outstanding = 0
    private var notifications: [DispatchNotification] = []

    public init() {}

    public func enter() {
        outstanding += 1
    }

    public func leave() {
        precondition(outstanding > 0, "Unbalanced DispatchGroup.leave().")
        outstanding -= 1
        if outstanding == 0 {
            let ready = notifications
            notifications = []
            for notification in ready { notification.submit() }
        }
    }

    public func notify(
        qos: DispatchQoS = .unspecified, flags: DispatchWorkItemFlags = [], queue: DispatchQueue,
        execute work: @escaping () -> Void
    ) {
        notify(queue: queue, work: DispatchWorkItem(qos: qos, flags: flags, block: work))
    }

    public func notify(queue: DispatchQueue, work: DispatchWorkItem) {
        let notification = DispatchNotification(queue: queue, item: work)
        if outstanding == 0 { notification.submit() }
        else { notifications.append(notification) }
    }

    @available(*, noasync, message: "Wait from synchronous code only.")
    public func wait() {
        _ = wait(timeout: .distantFuture)
    }

    @available(*, noasync, message: "Wait from synchronous code only.")
    public func wait(timeout: DispatchTime) -> DispatchTimeoutResult {
        outstanding == 0 ? .success : .poll(timeout, operation: "DispatchGroup.wait")
    }
}

public final class DispatchWorkItem: @unchecked Sendable {
    let flags: DispatchWorkItemFlags
    private var block: (() -> Void)?
    private var completed = false
    private var notifications: [DispatchNotification] = []
    public private(set) var isCancelled = false

    public init(qos: DispatchQoS = .unspecified, flags: DispatchWorkItemFlags = [], block: @escaping () -> Void) {
        flags.validate()
        self.flags = flags
        self.block = block
    }

    public func perform() {
        if !isCancelled { block?() }
        if isCancelled { block = nil }
        completed = true
        let ready = notifications
        notifications = []
        for notification in ready { notification.submit() }
    }

    public func cancel() {
        isCancelled = true
    }

    public func notify(
        qos: DispatchQoS = .unspecified, flags: DispatchWorkItemFlags = [], queue: DispatchQueue,
        execute: @escaping () -> Void
    ) {
        notify(queue: queue, execute: DispatchWorkItem(qos: qos, flags: flags, block: execute))
    }

    public func notify(queue: DispatchQueue, execute: DispatchWorkItem) {
        let notification = DispatchNotification(queue: queue, item: execute)
        if completed { notification.submit() }
        else { notifications.append(notification) }
    }

    public func wait() {
        _ = wait(timeout: .distantFuture)
    }

    public func wait(timeout: DispatchTime) -> DispatchTimeoutResult {
        completed ? .success : .poll(timeout, operation: "DispatchWorkItem.wait")
    }
}

private struct DispatchNotification {
    let queue: DispatchQueue
    let item: DispatchWorkItem

    func submit() {
        queue.async(execute: item)
    }
}
#endif
