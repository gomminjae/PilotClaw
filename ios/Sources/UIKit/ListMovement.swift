#if os(WASI)
import Foundation
import PilotClawRuntime

struct ListMovement {
    let source: IndexPath
    var target: IndexPath?
    var position: CGPoint

    func accepts(_ destination: IndexPath, counts: [Int]) -> Bool {
        guard destination.count == 2, counts.indices.contains(destination.section) else { return false }
        let limit = counts[destination.section] + (destination.section == source.section ? 0 : 1)
        return (0..<limit).contains(destination.item)
    }

    func mapping(before: [Int], after: [Int], revision: UInt) -> ListUpdateMapping? {
        guard let target, target != source else { return nil }
        var updates = ListBatch.Updates(counts: before, revision: revision)
        updates.items.add(.move(source, target))
        return updates.mapping(to: after)
    }

    func slot(for path: IndexPath) -> IndexPath {
        guard let target, target.section == source.section, path.section == source.section else { return path }
        if source.item < path.item, path.item <= target.item {
            return IndexPath(item: path.item - 1, section: path.section)
        }
        if target.item <= path.item, path.item < source.item {
            return IndexPath(item: path.item + 1, section: path.section)
        }
        return path
    }
}

@MainActor
final class ListReorderScroll {
    private var pointer: CGPoint?
    private var revision: UInt = 0
    private var pending: UInt32?

    func stop() {
        revision &+= 1
        pointer = nil
        if let pending { cancelPreviewAction(pending) }
        pending = nil
    }

    func track(_ point: CGPoint, in scroll: UIScrollView, axis: UICollectionViewFlowLayout.ScrollDirection,
               update: @escaping @MainActor (CGPoint) -> Void) {
        pointer = CGPoint(x: point.x - scroll.bounds.minX, y: point.y - scroll.bounds.minY)
        schedule(in: scroll, axis: axis, update: update)
    }

    private func schedule(in scroll: UIScrollView, axis: UICollectionViewFlowLayout.ScrollDirection,
                          update: @escaping @MainActor (CGPoint) -> Void) {
        guard pending == nil, offset(in: scroll, axis: axis) != nil else { return }
        let revision = self.revision
        pending = schedulePreviewAction(after: 0.032) { [weak self, weak scroll] in
            guard let self, let scroll, self.revision == revision else { return }
            pending = nil
            guard let next = offset(in: scroll, axis: axis), let pointer else { return }
            scroll.contentOffset = next
            guard self.revision == revision else { return }
            update(CGPoint(x: pointer.x + next.x, y: pointer.y + next.y))
            schedule(in: scroll, axis: axis, update: update)
        }
    }

    private func offset(in scroll: UIScrollView, axis: UICollectionViewFlowLayout.ScrollDirection) -> CGPoint? {
        guard scroll.window != nil, scroll.isScrollEnabled, let pointer,
              CGRect(origin: .zero, size: scroll.bounds.size).contains(pointer) else { return nil }
        let viewport = axis.primary(scroll.bounds.size)
        let position = axis.primary(pointer)
        let edge = min(30, viewport / 4)
        let limit = max(0, axis.primary(scroll.contentSize) - viewport)
        let current = axis.primary(scroll.contentOffset)
        let delta: CGFloat
        if position < edge {
            delta = -12 * (1 - position / edge)
        } else if position > viewport - edge {
            delta = 12 * (1 - (viewport - position) / edge)
        } else {
            return nil
        }
        let next = min(limit, max(0, current + delta))
        guard next != current else { return nil }
        return axis.point(primary: next, cross: axis.cross(scroll.contentOffset))
    }
}

@MainActor
final class ListReorderHandle: UIView, PreviewEmbeddedView {
    static let width: CGFloat = 44
    var name = "item"
    var canMoveEarlier = false
    var canMoveLater = false
    var tint: UIColor?
    var showsSeparator = false
    var onDrag: ((GestureEvent.Phase, CGPoint) -> Void)?
    var onStep: ((Int) -> Void)?
    private var showsSteps = false
    private var dragOrigin: CGPoint?
    private var gesture = Preview.allocateViewID()
    private let grip = Preview.allocateViewID()
    private let canvas = Preview.allocateViewID()
    private let earlier = Preview.allocateViewID()
    private let later = Preview.allocateViewID()
    private static let defaultTint = UIColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1)

    func reset() {
        showsSteps = false
        dragOrigin = nil
        gesture = Preview.allocateViewID()
    }

    func previewContent(size: CGSize, enabled: Bool) throws -> (Element, [UInt32: Control]) {
        guard enabled else { return (icon(size), [:]) }
        let gesture = self.gesture
        var controls: [UInt32: Control] = [gesture: .gesture { [weak self] event in
            guard let self, self.gesture == gesture, !isHidden,
                  let scroll = superview?.superview as? UIScrollView else { return }
            receive(event, in: scroll)
        }]
        let content: Element
        if showsSteps {
            let half = size.height / 2
            let items = [(earlier, "↑", "Move \(name) earlier", -1, canMoveEarlier),
                         (later, "↓", "Move \(name) later", 1, canMoveLater)]
            content = .positioned(width: size.width, height: size.height, children: items.enumerated().map { index, item in
                let (id, label, name, step, available) = item
                controls[id] = .tap { [weak self] in
                    guard let self, self.gesture == gesture, available, !isHidden else { return }
                    showsSteps = false
                    onStep?(step)
                }
                return PositionedElement(frame: CGRect(x: 0, y: CGFloat(index) * half, width: size.width, height: half),
                    element: .button(id: id, label: label, enabled: available, accessibilityLabel: name, plain: true))
            })
        } else {
            controls[grip] = .tap { [weak self] in
                guard self?.gesture == gesture else { return }
                self?.showsSteps = true
            }
            content = .buttonContent(id: grip, enabled: true, plain: true, accessibilityLabel: "Reorder \(name)", child: icon(size))
        }
        return (.gesture(id: gesture, spec: .drag(minimumDistance: 5), priority: .high,
                         blocksTouchScroll: true, child: content), controls)
    }

    private func receive(_ event: GestureEvent, in scroll: UIScrollView) {
        showsSteps = false
        let origin = dragOrigin ?? CGPoint(x: previewWindowOrigin.x - scroll.previewWindowOrigin.x,
                                          y: previewWindowOrigin.y - scroll.previewWindowOrigin.y)
        let point = CGPoint(x: origin.x + event.location.x + scroll.bounds.minX,
                            y: origin.y + event.location.y + scroll.bounds.minY)
        dragOrigin = event.phase == .changed ? origin : nil
        onDrag?(event.phase, point)
    }

    private func icon(_ size: CGSize) -> Element {
        let x = size.width / 2
        let y = size.height / 2
        var path = [-4.0, 0, 4].flatMap { offset in
            [CanvasPathElement.move(x: x - 8, y: y + offset), .line(x: x + 8, y: y + offset)]
        }
        if showsSeparator { path += [.move(x: 1, y: size.height / 4), .line(x: 1, y: size.height * 3 / 4)] }
        let command = CanvasCommand(path: path, rgba: (tint ?? Self.defaultTint).rgba, transform: [1, 0, 0, 1, 0, 0],
                                    stroke: StrokeSpec(width: 2, inset: false, cap: "round", join: "miter",
                                                       dash: [], phase: 0), evenOdd: false)
        return .canvas(id: canvas, width: size.width, height: size.height, commands: [command])
    }
}
#endif
