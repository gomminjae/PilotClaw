#if os(WASI)
import PilotClawRuntime
import SwiftOpenUI
import UIKit

private struct IsScrollEnabledKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    public internal(set) var isScrollEnabled: Bool {
        get { self[IsScrollEnabledKey.self] }
        set { self[IsScrollEnabledKey.self] = newValue }
    }
}

private struct ScrollDisabledView<Content: View>: View, PreviewEnvironmentModifier {
    let content: Content
    let disabled: Bool

    var body: Never { fatalError("ScrollDisabledView is a primitive view.") }
    var environmentContent: any View { content }

    func applying(to environment: EnvironmentValues) -> EnvironmentValues {
        environment.setting(\.isScrollEnabled, to: environment.isScrollEnabled && !disabled)
    }
}

extension View {
    public func scrollDisabled(_ disabled: Bool) -> some View {
        ScrollDisabledView(content: self, disabled: disabled)
    }

    public func scrollPosition<ID: Hashable>(id: Binding<ID?>, anchor: UnitPoint? = nil) -> some View {
        ScrollPositionView(
            content: self,
            scrollBinding: PreviewScrollBinding(
                anchor: anchor,
                read: { id.wrappedValue.map(AnyHashable.init) },
                accepts: { $0.base is ID },
                write: { if let value = $0.base as? ID { id.wrappedValue = value } }
            )
        )
    }

    public func scrollTargetLayout(isEnabled: Bool = true) -> some View {
        ScrollTargetLayoutView(content: self, isEnabled: isEnabled)
    }
}

@MainActor
protocol PreviewScrollPositionModifier {
    var scrollContent: any View { get }
    var scrollBinding: PreviewScrollBinding { get }
}

private struct ScrollPositionView<Content: View>: View, PreviewScrollPositionModifier {
    let content: Content
    let scrollBinding: PreviewScrollBinding

    var scrollContent: any View { content }
    var body: Never { fatalError("ScrollPositionView is a primitive view.") }
}

private struct ScrollTargetLayoutView<Content: View>: View, PreviewScrollTargetLayout {
    let content: Content
    let isEnabled: Bool

    var targetLayoutContent: any View { content }
    var body: Never { fatalError("ScrollTargetLayoutView is a primitive view.") }
}

@MainActor
protocol PreviewScrollTargetLayout {
    var targetLayoutContent: any View { get }
    var isEnabled: Bool { get }
}

struct PreviewScrollBinding {
    let anchor: UnitPoint?
    let read: () -> AnyHashable?
    let accepts: (AnyHashable) -> Bool
    let write: (AnyHashable) -> Void
}

@MainActor
protocol PreviewScrollReaderContent {
    func content(using proxy: ScrollViewProxy) -> any View
}

extension ScrollViewReader: PreviewScrollReaderContent {
    func content(using proxy: ScrollViewProxy) -> any View { content(proxy) }
}

@MainActor
final class PreviewScrollReader {
    private struct Request {
        let key: AnyHashable
        let anchor: UnitPoint?
        let animated: Bool
    }

    private var requests: [Request] = []
    var scrollViews: [PreviewScrollTargets] = []

    var proxy: ScrollViewProxy {
        var proxy = ScrollViewProxy()
        proxy.scrollToAction = { [weak self] key, anchor in
            self?.requests.append(Request(key: key, anchor: anchor, animated: getCurrentAnimation() != nil))
            schedulePreviewRefresh { [weak self] in
                MainActor.assumeIsolated { self?.requests.isEmpty == false }
            }
        }
        return proxy
    }

    func resolveRequests() {
        for request in requests {
            for scroll in scrollViews {
                guard let target = scroll.readerTargets[request.key] else { continue }
                scroll.host.scroll(to: target, anchor: request.anchor, animated: request.animated)
                break
            }
        }
        requests.removeAll()
    }
}

@MainActor
final class PreviewScrollTargets {
    let host: PreviewScrollView
    let hasReader: Bool
    var readerTargets: [AnyHashable: UInt32] = [:]
    var bindingTargets: [AnyHashable: UInt32] = [:]

    init(host: PreviewScrollView, hasReader: Bool) {
        self.host = host
        self.hasReader = hasReader
    }
}

@MainActor
protocol PreviewLazyStack {
    var scrollRows: [(path: ViewPath, view: any View)] { get }
    var scrollAxis: String { get }
    var scrollAlignment: String { get }
    var scrollSpacing: Double? { get }
    var scrollPins: PinnedScrollableViews { get }
}

extension LazyVStack: PreviewLazyStack {
    var scrollRows: [(path: ViewPath, view: any View)] { previewLazyRows(items, contentBuilder) }
    var scrollAxis: String { "vertical" }
    var scrollAlignment: String { alignment.previewAlignment }
    var scrollSpacing: Double? { spacingInPoints.map { Double($0) } }
    var scrollPins: PinnedScrollableViews { pinnedViews }
}

extension LazyHStack: PreviewLazyStack {
    var scrollRows: [(path: ViewPath, view: any View)] { previewLazyRows(items, contentBuilder) }
    var scrollAxis: String { "horizontal" }
    var scrollAlignment: String { alignment.previewAlignment }
    var scrollSpacing: Double? { spacingInPoints.map { Double($0) } }
    var scrollPins: PinnedScrollableViews { pinnedViews }
}

@MainActor
private func previewLazyRows<Item, Content: View>(
    _ items: [Item], _ content: (Item) -> Content
) -> [(path: ViewPath, view: any View)] {
    items.enumerated().map { index, item in
        let component: ViewPathComponent
        if let item = item as? any Identifiable {
            component = .element(previewItemID(item))
        } else {
            component = .child(index)
        }
        return (ViewPath([component]), content(item))
    }
}

private func previewItemID<Item: Identifiable>(_ item: Item) -> AnyHashable {
    AnyHashable(item.id)
}

@MainActor
final class PreviewScrollView: PreviewUIViewHost {
    private struct Request {
        let target: UInt32
        let anchor: UnitPoint?
        let animated: Bool
        let fromBinding: Bool
    }

    let view = UIScrollView()
    var axes: Axis = .vertical
    private(set) var requestID: UInt32?
    private var request: Request?
    private var binding: PreviewScrollBinding?
    private var bindingValue: AnyHashable?
    private var bindingTarget: UInt32?
    private var bindingTargets: [UInt32: AnyHashable] = [:]
    private var bindingFrame: CGRect?
    private var targetFrames: [UInt32: CGRect] = [:]
    private var targetOrder: [UInt32] = []
    private var bindingScrollRevision: UInt32?
    private var reportedOffset: CGPoint?

    init(id: UInt32) { view.previewScrollID = id }

    func updateBinding(_ binding: PreviewScrollBinding?, targets: [AnyHashable: UInt32], animated: Bool) {
        self.binding = binding
        bindingTargets = Dictionary(targets.compactMap { key, target in
            binding?.accepts(key) == true ? (target, key) : nil
        }, uniquingKeysWith: { first, _ in first })
        let value = binding?.read()
        let target = value.flatMap { targets[$0] }
        guard bindingValue != value || bindingTarget != target else { return }
        bindingValue = value
        bindingTarget = target
        bindingFrame = nil
        if let target {
            scroll(to: target, anchor: binding?.anchor, animated: animated, fromBinding: true)
        } else if request?.fromBinding == true {
            request = nil
        }
    }

    func scroll(to target: UInt32, anchor: UnitPoint?, animated: Bool, fromBinding: Bool = false) {
        requestID = Preview.allocateViewID()
        request = Request(target: target, anchor: anchor, animated: animated, fromBinding: fromBinding)
    }

    func recordOffset(_ offset: CGPoint, revision: UInt32, finished: Bool) -> Bool {
        guard revision == view.previewScrollPosition.revision else { return false }
        let changed = view.recordScrollOffset(offset, revision: revision, programmatic: true, finished: finished)
        let moved = offset != reportedOffset
        reportedOffset = offset
        if revision == bindingScrollRevision {
            if finished { bindingScrollRevision = nil }
            return changed
        }
        guard moved, request == nil, let binding, binding.read() == bindingValue else { return changed }

        let viewport = CGRect(origin: offset, size: view.bounds.size)
        let vertical = axes.contains(.vertical)
        let anchor = binding.anchor
        let guide = vertical
            ? viewport.minY + viewport.height * (anchor?.y ?? 0)
            : viewport.minX + viewport.width * (anchor?.x ?? 0)
        var best: (id: UInt32, key: AnyHashable, frame: CGRect, distance: CGFloat)?
        for id in targetOrder {
            guard let key = bindingTargets[id], let frame = targetFrames[id], frame.intersects(viewport) else { continue }
            let start = vertical ? frame.minY : frame.minX
            let end = vertical ? frame.maxY : frame.maxX
            let distance = max(start - guide, guide - end, 0)
            if best.map({ distance < $0.distance }) ?? true {
                best = (id, key, frame, distance)
            }
        }
        guard let best, best.key != bindingValue else { return changed }
        bindingValue = best.key
        bindingTarget = best.id
        bindingFrame = best.frame
        binding.write(best.key)
        return true
    }

    func mount(in parent: UIView, layout: HostedViewLayout, moves: inout [UIViewController]) -> UIView {
        if view.superview !== parent { parent.addSubview(view) }
        let previousSize = view.bounds.size
        view.frame = layout.frame
        view.contentSize = layout.scrollContentSize ?? .zero
        let offset = view.contentOffset
        let x = min(max(0, offset.x), max(0, view.contentSize.width - view.bounds.width))
        let y = min(max(0, offset.y), max(0, view.contentSize.height - view.bounds.height))
        view.recordScrollOffset(CGPoint(x: x, y: y), revision: view.previewScrollPosition.revision,
                                programmatic: true, finished: false)

        targetFrames.removeAll(keepingCapacity: true)
        targetOrder.removeAll(keepingCapacity: true)
        for target in layout.scrollTargets ?? [] {
            let frame = target.frame
            if let previous = targetFrames[target.id] {
                targetFrames[target.id] = previous.union(frame)
            } else {
                targetFrames[target.id] = frame
                targetOrder.append(target.id)
            }
        }
        let frame = bindingTarget.flatMap { targetFrames[$0] }
        if let request {
            // A button can mutate the rows and request a jump in the same update.
            // Wait for the layout that acknowledges this request.
            if layout.scrollRequest == requestID {
                self.request = nil
                if let target = targetFrames[request.target] {
                    reveal(target, anchor: request.anchor, animated: request.animated, fromBinding: request.fromBinding)
                }
            }
        } else if let frame, let bindingFrame, frame != bindingFrame || view.bounds.size != previousSize {
            reveal(frame, anchor: nil, animated: false, fromBinding: true)
        }
        bindingFrame = frame
        return view
    }

    private func reveal(_ frame: CGRect, anchor: UnitPoint?, animated: Bool, fromBinding: Bool) {
        let previous = view.contentOffset
        let size = view.bounds.size
        func aligned(_ start: CGFloat, _ length: CGFloat, _ visible: CGFloat,
                     _ content: CGFloat, _ current: CGFloat, _ alignment: Double?) -> CGFloat {
            let end = start + length - visible
            let offset = alignment.map { start + $0 * (length - visible) }
                ?? min(max(current, min(start, end)), max(start, end))
            return min(max(offset, 0), max(content - visible, 0))
        }
        let x = axes.contains(.horizontal)
            ? aligned(frame.minX, frame.width, size.width, view.contentSize.width, previous.x, anchor?.x) : previous.x
        let y = axes.contains(.vertical)
            ? aligned(frame.minY, frame.height, size.height, view.contentSize.height, previous.y, anchor?.y) : previous.y
        let revision = view.previewScrollPosition.revision
        view.setContentOffset(CGPoint(x: x, y: y), animated: animated)
        let nextRevision = view.previewScrollPosition.revision
        if fromBinding && nextRevision != revision { bindingScrollRevision = nextRevision }
    }

    func unmount() { view.removeFromSuperview() }
    func dismantle() { unmount() }
}
#endif
