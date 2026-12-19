#if os(WASI)
import Synchronization

@_spi(NetworkPreview) public enum PreviewConnectivity {
    private struct State: Sendable {
        var isOnline = false
        var nextID: UInt64 = 0
        var observers: [UInt64: @Sendable (Bool) -> Void] = [:]
    }

    private static let state = Mutex(State())

    // Observers enqueue delivery on the guest scheduler. Enqueue the initial sample
    // under the same lock as changes so a new observer sees samples in order.
    public static func observe(_ enqueue: @escaping @Sendable (Bool) -> Void) -> UInt64 {
        state.withLock { state in
            let id = state.nextID
            state.nextID += 1
            state.observers[id] = enqueue
            enqueue(state.isOnline)
            return id
        }
    }

    public static func removeObserver(_ id: UInt64) {
        _ = state.withLock { $0.observers.removeValue(forKey: id) }
    }

    fileprivate static func update(isOnline: Bool) {
        state.withLock { state in
            guard state.isOnline != isOnline else { return }
            state.isOnline = isOnline
            for enqueue in state.observers.values {
                enqueue(isOnline)
            }
        }
    }
}

@c(pilotclaw_app_set_connectivity)
public func setPreviewConnectivity(_ online: UInt32) {
    PreviewConnectivity.update(isOnline: online == 1)
}
#endif
