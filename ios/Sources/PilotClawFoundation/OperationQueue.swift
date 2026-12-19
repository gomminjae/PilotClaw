#if os(WASI)
import PilotClawDispatch
import Foundation
import PilotClawRuntime

/// A serial queue for synchronous block operations in the single-threaded WASI guest.
public final class OperationQueue: NSObject, @unchecked Sendable {
    public static let defaultMaxConcurrentOperationCount = -1
    public static let main: OperationQueue = {
        let queue = OperationQueue()
        queue.underlyingQueue = .main
        queue.maxConcurrentOperationCount = 1
        return queue
    }()

    private nonisolated(unsafe) static var executing: OperationQueue?

    public static var current: OperationQueue? {
        executing ?? (isOnPreviewMainExecutor() ? main : nil)
    }

    public var name: String?
    public var qualityOfService: QualityOfService = .default
    public var maxConcurrentOperationCount = defaultMaxConcurrentOperationCount {
        didSet {
            precondition(maxConcurrentOperationCount == 1 ||
                         maxConcurrentOperationCount == Self.defaultMaxConcurrentOperationCount,
                         "WASI OperationQueue supports serial block operations.")
        }
    }

    public var underlyingQueue: DispatchQueue? {
        didSet {
            precondition(!scheduled && operations.isEmpty, "Set the underlying queue before adding operations.")
        }
    }

    public var isSuspended = false {
        didSet { scheduleNext() }
    }

    private let defaultQueue = DispatchQueue(label: "org.pilotclaw.operation-queue")
    private var operations: [@Sendable () -> Void] = []
    private var scheduled = false

    public func addOperation(_ block: @escaping @Sendable () -> Void) {
        operations.append(block)
        scheduleNext()
    }

    package func deliverNotification(_ block: @escaping @Sendable () -> Void) {
        if Self.current === self {
            block()
            return
        }
        if !scheduled, !isSuspended,
           (underlyingQueue ?? defaultQueue).runSynchronouslyIfAvailable({ run(block) }) { return }
        // A host turn is required when waiting would block the guest.
        addOperation(block)
    }

    private func scheduleNext() {
        guard !scheduled, !isSuspended, !operations.isEmpty else { return }
        scheduled = true
        (underlyingQueue ?? defaultQueue).async {
            self.runNext()
        }
    }

    private func runNext() {
        defer {
            scheduled = false
            scheduleNext()
        }
        guard !isSuspended else { return }
        run(operations.removeFirst())
    }

    private func run(_ block: () -> Void) {
        let previous = Self.executing
        Self.executing = self
        defer { Self.executing = previous }
        block()
    }
}
#endif
