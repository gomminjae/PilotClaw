#if os(WASI)
import PilotClawRuntime

open class UIRefreshControl: UIControl {
    open private(set) var isRefreshing = false

    var previewPull = PreviewRefreshPull()
    var previewGestureID: UInt32?

    open func beginRefreshing() {
        previewPull.reset()
        isRefreshing = true
    }

    open func endRefreshing() {
        previewPull.reset()
        isRefreshing = false
    }

    func receivePull(_ event: GestureEvent) {
        guard previewPull.handle(event, refreshing: isRefreshing) else { return }
        beginRefreshing()
        sendActions(for: .valueChanged)
    }
}
#endif
