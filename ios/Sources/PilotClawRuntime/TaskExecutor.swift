#if os(WASI)
@_spi(ExperimentalCustomExecutors) @_spi(ExperimentalScheduling) import _Concurrency
import Synchronization

@_extern(wasm, module: "pilotclaw_tasks", name: "schedule")
private func scheduleOnHost(_ token: UInt32, _ milliseconds: Double)

@_extern(wasm, module: "pilotclaw_tasks", name: "cancel")
private func cancelOnHost(_ token: UInt32)

private enum PendingTasks {
    private struct Queue: Sendable {
        var nextToken: UInt32 = 0
        var jobs: [UInt32: @Sendable () -> Bool] = [:]
    }

    private static let queue = Mutex(Queue())

    @discardableResult
    static func schedule(after delay: Double, _ job: @escaping @Sendable () -> Bool) -> UInt32 {
        let token = queue.withLock { queue in
            let token = queue.nextToken
            queue.nextToken &+= 1
            precondition(queue.jobs.updateValue(job, forKey: token) == nil, "A Swift task token is still pending.")
            return token
        }
        scheduleOnHost(token, delay)
        return token
    }

    static func cancel(_ token: UInt32) {
        if queue.withLock({ $0.jobs.removeValue(forKey: token) }) != nil {
            cancelOnHost(token)
        }
    }

    static func run(_ token: UInt32) -> Bool {
        let job = queue.withLock { $0.jobs.removeValue(forKey: token) }
        return job?() ?? false
    }
}

@MainActor
package func schedulePreviewAction(after seconds: Double, _ action: @escaping @MainActor @Sendable () -> Void) -> UInt32 {
    PendingTasks.schedule(after: seconds * 1000) {
        MainActor.assumeIsolated { action() }
        return true
    }
}

package func cancelPreviewAction(_ token: UInt32) {
    PendingTasks.cancel(token)
}

private final class PreviewExecutor: MainExecutor, TaskExecutor, SchedulingExecutor {
    private static let runningOffMain = Mutex(false)
    private let main: Bool

    init(main: Bool) { self.main = main }

    func enqueue(_ job: consuming ExecutorJob) {
        schedule(UnownedJob(job), after: 0)
    }

    func enqueue<C: Clock>(
        _ job: consuming ExecutorJob, after delay: C.Duration, tolerance: C.Duration?, clock: C
    ) {
        guard let duration = delay as? Duration else {
            preconditionFailure("The iOS preview executor requires a clock with Swift.Duration.")
        }
        let parts = duration.components
        let milliseconds = Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1_000_000_000_000_000
        schedule(UnownedJob(job), after: max(milliseconds, 0))
    }

    func enqueue<C: Clock>(
        _ job: consuming ExecutorJob, at instant: C.Instant, tolerance: C.Duration?, clock: C
    ) {
        enqueue(job, after: clock.now.duration(to: instant), tolerance: tolerance, clock: clock)
    }

    private func schedule(_ job: UnownedJob, after milliseconds: Double) {
        schedule(after: milliseconds) {
            if self.main {
                job.runSynchronously(on: self.asUnownedSerialExecutor())
            } else {
                job.runSynchronously(on: self.asUnownedTaskExecutor())
            }
        }
    }

    func schedule(after milliseconds: Double, _ work: @escaping @Sendable () -> Void) {
        PendingTasks.schedule(after: milliseconds) {
            // The host invokes one token at a time. Each callback runs to completion.
            Self.runningOffMain.withLock { $0 = !self.main }
            defer { Self.runningOffMain.withLock { $0 = false } }
            work()
            return true
        }
    }

    func isIsolatingCurrentContext() -> Bool? {
        // Host entry points run synchronously on the WASIp1 instance's only thread.
        // Work entered through the global executor does not inherit MainActor.
        main && !Self.runningOffMain.withLock { $0 }
    }

    func checkIsolated() {
        precondition(isIsolatingCurrentContext() == true, "Expected the iOS preview's main executor.")
    }

    // The reactor's host owns the event loop.
    func run() throws {}
    func stop() {}
}

private enum PreviewExecutorFactory: ExecutorFactory {
    static let main = PreviewExecutor(main: true)
    static let global = PreviewExecutor(main: false)
    static let mainExecutor: any MainExecutor = main
    static let defaultExecutor: any TaskExecutor = global
    static let installed = Mutex(false)
}

package func schedulePreviewCallback(
    onMainExecutor: Bool, afterMilliseconds: Double = 0, _ work: @escaping @Sendable () -> Void
) {
    let executor = onMainExecutor ? PreviewExecutorFactory.main : PreviewExecutorFactory.global
    executor.schedule(after: afterMilliseconds, work)
}

package func isOnPreviewMainExecutor() -> Bool {
    PreviewExecutorFactory.mainExecutor.isIsolatingCurrentContext() == true
}

package func schedulePreviewRefresh(_ isNeeded: @escaping @Sendable () -> Bool) {
    PendingTasks.schedule(after: 0, isNeeded)
}

@c(pilotclaw_app_install_executors)
public func installPreviewExecutors() {
    PreviewExecutorFactory.installed.withLock { installed in
        guard !installed else { return }
        _createExecutors(factory: PreviewExecutorFactory.self)
        installed = true
    }
}

@c(pilotclaw_app_run_task)
public func runPreviewTask(_ token: UInt32) -> Int32 {
    // A job can cancel another token from the same batch. Superseded refreshes also need no render.
    PendingTasks.run(token) ? 0 : 1
}
#endif
