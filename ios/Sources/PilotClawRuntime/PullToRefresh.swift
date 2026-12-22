#if os(WASI)
@MainActor
package struct PreviewRefreshPull {
    private static let threshold = 64.0
    private var fraction: Double?
    private var indicatorIDs: (ring: UInt32, background: UInt32, progress: UInt32)?

    package init() {}

    package mutating func reset() { fraction = nil }

    package mutating func handle(_ event: GestureEvent, refreshing: Bool) -> Bool {
        let distance = event.y - event.startY
        switch event.phase {
        case .changed where !refreshing:
            fraction = min(max(0, distance / Self.threshold), 1)
        case .ended:
            reset()
            return !refreshing && distance >= Self.threshold
        case .cancelled:
            reset()
        default:
            break
        }
        return false
    }

    package mutating func surface(above scroll: Element, refreshing: Bool) -> Element {
        guard refreshing || fraction != nil else { return scroll }
        let ids = indicatorIDs ?? (Preview.allocateViewID(), Preview.allocateViewID(), Preview.allocateViewID())
        indicatorIDs = ids
        let fraction = refreshing ? nil : fraction
        let indicator = Element.progressIndicator(id: ids.ring, diameter: 22, fraction: fraction, rgba: [0, 122, 255, 255])
        let padded = Element.padding(top: 6, bottom: 6, leading: 6, trailing: 6, child: indicator)
        let bubble = Element.background(id: ids.background, rgba: [245, 245, 250, 255], child: padded)
        let progress = Element.progress(id: ids.progress, fraction: fraction, child: bubble)
        return .layer(front: true, horizontal: "center", vertical: "start", child: scroll,
                      decoration: .hitTestingDisabled(child: progress))
    }
}
#endif
