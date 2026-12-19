#if os(WASI)
@_spi(NetworkPreview) import PilotClawRuntime
import Synchronization
@_exported import class PilotClawDispatch.DispatchQueue

public struct NWPath: Equatable, Sendable {
    public enum Status: Sendable {
        case satisfied
        case unsatisfied
        case requiresConnection
    }

    public let status: Status

    fileprivate init(status: Status) {
        self.status = status
    }
}

public final class NWPathMonitor: Sendable {
    private typealias Handler = @Sendable (NWPath) -> Void

    private struct State: Sendable {
        var path = NWPath(status: .unsatisfied)
        var handler: Handler?
        var queue: DispatchQueue?
        var observerID: UInt64?
    }

    private let state = Mutex(State())

    public init() {}

    deinit { cancel() }

    public var currentPath: NWPath {
        state.withLock { $0.path }
    }

    public var queue: DispatchQueue? {
        state.withLock { $0.queue }
    }

    @preconcurrency public var pathUpdateHandler: (@Sendable (NWPath) -> Void)? {
        get { state.withLock { $0.handler } }
        set {
            var previous = newValue
            state.withLock { swap(&$0.handler, &previous) }
            withExtendedLifetime(previous) {}
        }
    }

    public func start(queue: DispatchQueue) {
        state.withLock { state in
            guard state.queue == nil else { return }
            state.queue = queue
            state.observerID = PreviewConnectivity.observe { [weak self] online in
                let path = NWPath(status: online ? .satisfied : .unsatisfied)
                queue.async { [weak self] in self?.deliver(path) }
            }
        }
    }

    public func cancel() {
        var handler: Handler?
        let id = state.withLock { state -> UInt64? in
            guard let id = state.observerID else { return nil }
            state.observerID = nil
            // A one-shot handler can capture its own monitor. Release it after unlocking.
            swap(&state.handler, &handler)
            return id
        }
        if let id { PreviewConnectivity.removeObserver(id) }
        withExtendedLifetime(handler) {}
    }

    private func deliver(_ path: NWPath) {
        let handler = state.withLock { state -> Handler? in
            guard state.observerID != nil else { return nil }
            state.path = path
            return state.handler
        }
        handler?(path)
    }
}
#endif
