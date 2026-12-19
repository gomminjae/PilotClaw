import Dispatch
import SwiftUI
import Synchronization

@main
struct DispatchApp: App {
    var body: some Scene {
        WindowGroup("Dispatch") { DispatchScreen() }
    }
}

@MainActor
private struct DispatchScreen {
    @State private var mainOrder: [Int] = []
    @State private var serialOrder: [Int] = []
    @State private var delayResult = "Pending"
    @State private var cancelledBodyRan = false
    @State private var callbacks = "Pending"
    @State private var started = false

    nonisolated init() {}

    var body: some View {
        VStack {
            Button("Run queues") {
                started = true
                runQueues()
            }
            .disabled(started)
            Text("Main: " + String(describing: mainOrder))
            Text("Serial: " + String(describing: serialOrder))
            Text("Delay: \(delayResult)")
            Text("Cancelled body ran: " + String(cancelledBodyRan))
            Text("Callbacks: \(callbacks)")
        }
    }

    private func runQueues() {
        let root = DispatchQueue(label: "example.root", qos: .utility)
        let serial = DispatchQueue(label: "example.child", attributes: .initiallyInactive)
        let unrelated = DispatchQueue(label: serial.label)
        let childKey = DispatchSpecificKey<String>()
        let rootKey = DispatchSpecificKey<String>()
        root.setSpecific(key: rootKey, value: "root")
        serial.setSpecific(key: childKey, value: "child")
        serial.setTarget(queue: root)

        let semaphore = DispatchSemaphore(value: 1)
        semaphore.wait()
        precondition(semaphore.wait(timeout: .now()) == .timedOut)
        precondition(semaphore.signal() == 0)
        precondition(semaphore.wait(timeout: .distantFuture) == .success)

        precondition(unrelated.sync {
            dispatchPrecondition(condition: .onQueue(unrelated))
            return DispatchQueue.getSpecific(key: childKey) == nil
        })

        let group = DispatchGroup()
        let values = Mutex<[Int]>([])
        let global = DispatchQueue.global(qos: .utility)
        precondition(global === DispatchQueue.global(qos: .utility))
        let reporting = DispatchQueue(label: "example.reporting", attributes: .concurrent, target: global)
        for value in 1...4 {
            serial.async(group: group) {
                dispatchPrecondition(condition: .onQueue(serial))
                dispatchPrecondition(condition: .onQueue(root))
                dispatchPrecondition(condition: .onQueueAsBarrier(root))
                dispatchPrecondition(condition: .notOnQueue(unrelated))
                dispatchPrecondition(condition: .notOnQueue(.main))
                precondition(DispatchQueue.getSpecific(key: rootKey) == "root")
                precondition(DispatchQueue.getSpecific(key: childKey) == "child")
                precondition(serial.getSpecific(key: rootKey) == nil)
                values.withLock { $0.append(value) }
            }
        }
        precondition(group.wait(timeout: .now()) == .timedOut)
        serial.activate()

        group.notify(queue: root) {
            dispatchPrecondition(condition: .notOnQueue(serial))
            precondition(DispatchQueue.getSpecific(key: childKey) == nil)
            let order = values.withLock { $0 }
            reporting.async(flags: .barrier) {
                dispatchPrecondition(condition: .onQueueAsBarrier(reporting))
                dispatchPrecondition(condition: .onQueue(global))
                self.publishSerialOrder(order)
            }
        }
    }

    private nonisolated func publishSerialOrder(_ order: [Int]) {
        for value in 1...4 {
            DispatchQueue.main.async {
                dispatchPrecondition(condition: .onQueue(.main))
                MainActor.preconditionIsolated()
                self.mainOrder.append(value)
                if value == 4 {
                    self.serialOrder = order
                    self.scheduleDelayedWork()
                }
            }
        }
    }

    private func scheduleDelayedWork() {
        let mainChild = DispatchQueue(label: "example.main.child", target: .main)
        let start = DispatchTime.now()
        let deadline = start + .milliseconds(100)
        let cancelled = DispatchWorkItem {
            self.cancelledBodyRan = true
        }
        cancelled.notify(queue: mainChild) {
            dispatchPrecondition(condition: .onQueue(mainChild))
            dispatchPrecondition(condition: .onQueue(.main))
            precondition(DispatchTime.now() >= deadline)
            MainActor.assumeIsolated {
                self.callbacks = "Completed"
            }
        }

        DispatchQueue.main.asyncAfter(deadline: deadline, execute: cancelled)
        cancelled.cancel()
        precondition(cancelled.isCancelled)

        let finalDeadline = deadline + 0.05
        DispatchQueue.main.asyncAfter(deadline: finalDeadline) {
            MainActor.preconditionIsolated()
            self.delayResult = DispatchTime.now() >= finalDeadline ? "Elapsed" : "Early"
        }
    }
}

#if os(WASI)
extension DispatchScreen: @preconcurrency View {}
#else
extension DispatchScreen: View {}
#endif
