#if os(WASI)
import Foundation
import PilotClawRuntime

@MainActor
open class UIContextualAction: NSObject {
    public enum Style: Int, Sendable { case normal, destructive }
    public typealias Handler = (UIContextualAction, UIView, @escaping (Bool) -> Void) -> Void

    open private(set) var style: Style
    open private(set) var handler: Handler
    open var title: String?
    open var image: UIImage?
    private var customBackgroundColor: UIColor?
    open var backgroundColor: UIColor! {
        get { customBackgroundColor ?? (style == .destructive ? .systemRed : Self.normalBackground) }
        set { customBackgroundColor = newValue }
    }

    private static let normalBackground = UIColor(red: 142 / 255, green: 142 / 255, blue: 147 / 255, alpha: 1)

    public init(style: Style, title: String?, handler: @escaping Handler) {
        self.style = style
        self.title = title
        self.handler = handler
        super.init()
    }
}

@MainActor
open class UISwipeActionsConfiguration: NSObject {
    open private(set) var actions: [UIContextualAction]
    open var performsFirstActionWithFullSwipe = true

    public init(actions: [UIContextualAction]) {
        self.actions = actions
        super.init()
    }
}

@MainActor
struct TableSwipeIDs {
    let gesture = Preview.allocateViewID()
    let disclosure = Preview.allocateViewID()
}

enum TableSwipeEdge {
    case leading, trailing
}

struct TableSwipeRow {
    let ids: TableSwipeIDs
    let leading: UISwipeActionsConfiguration?
    let trailing: UISwipeActionsConfiguration?
}

@MainActor
final class TableRowSwipes {
    @MainActor
    private struct Action {
        let value: UIContextualAction
        let buttonID = Preview.allocateViewID()
        let backgroundID = Preview.allocateViewID()
        let titleID = Preview.allocateViewID()
        let imageID = Preview.allocateViewID()
    }

    @MainActor
    private final class Reveal {
        let rowID: UInt32
        let leading: [Action]
        let trailing: [Action]
        var running = false

        init(rowID: UInt32, leading: [UIContextualAction] = [], trailing: [UIContextualAction] = []) {
            self.rowID = rowID
            self.leading = leading.map(Action.init)
            self.trailing = trailing.map(Action.init)
        }
    }

    private var openRow: Reveal?

    func close() { openRow = nil }

    func close(for cell: UITableViewCell) {
        guard let id = cell.previewSwipeIDs?.gesture, openRow?.rowID == id else { return }
        close()
    }

    func rows(in table: UITableView) -> [ObjectIdentifier: TableSwipeRow] {
        guard let delegate = table.delegate as? any UITableViewDelegate else {
            close()
            return [:]
        }
        let cells = table.visibleCells.filter { !$0.isHidden && $0.isUserInteractionEnabled }
        var rows: [ObjectIdentifier: TableSwipeRow] = [:]
        for cell in cells {
            guard let path = table.indexPath(for: cell), table.delegate === delegate else { continue }
            let leading = delegate.tableView(table, leadingSwipeActionsConfigurationForRowAt: path)
            guard table.indexPath(for: cell) == path, table.delegate === delegate else { continue }
            let trailing = delegate.tableView(table, trailingSwipeActionsConfigurationForRowAt: path)
            guard table.indexPath(for: cell) == path, table.delegate === delegate else { continue }
            let existing = cell.previewSwipeIDs
            let isOpen = existing.map { openRow?.rowID == $0.gesture } ?? false
            let hasLeading = leading?.actions.isEmpty == false
            let hasTrailing = trailing?.actions.isEmpty == false
            guard hasLeading || hasTrailing || isOpen else { continue }
            let ids = existing ?? TableSwipeIDs()
            cell.previewSwipeIDs = ids
            rows[ObjectIdentifier(cell)] = TableSwipeRow(ids: ids, leading: hasLeading ? leading : nil,
                                                       trailing: hasTrailing ? trailing : nil)
        }
        if !rows.isEmpty {
            // Recognize horizontal drags across the table so an unavailable action cannot become a row tap.
            for cell in cells where cell.superview === table && rows[ObjectIdentifier(cell)] == nil {
                let ids = cell.previewSwipeIDs ?? TableSwipeIDs()
                cell.previewSwipeIDs = ids
                rows[ObjectIdentifier(cell)] = TableSwipeRow(ids: ids, leading: nil, trailing: nil)
            }
        }
        return rows
    }

    func render(
        _ row: TableSwipeRow, cell: UITableViewCell, scrollID: UInt32, size: CGSize,
        layoutDirection: UIUserInterfaceLayoutDirection, content: Element, controls: inout [UInt32: Control]
    ) throws -> Element {
        let isRightToLeft = layoutDirection == .rightToLeft
        let id = row.ids.gesture
        let reveal = openRow.flatMap { $0.rowID == id ? $0 : nil }
        let gesture = GestureSpec.rowSwipe(scrollID: scrollID, left: true, right: true)
        guard row.leading != nil || row.trailing != nil || reveal != nil else {
            return .gesture(id: id, spec: gesture, priority: .normal, child: content)
        }
        controls[id] = .gesture { [weak self, weak cell] event in
            guard let self, let cell, cell.previewSwipeIDs?.gesture == id, event.phase == .ended else { return }
            let distance = event.x - event.startX
            guard abs(distance) >= 36, !(self.openRow?.rowID == id && self.openRow?.running == true) else { return }
            let movesTowardTrailing = (distance > 0) != isRightToLeft
            let edge: TableSwipeEdge = movesTowardTrailing ? .leading : .trailing
            guard let group = edge == .leading ? row.leading : row.trailing else {
                self.close(for: cell)
                return
            }
            let next = Reveal(rowID: id, leading: edge == .leading ? group.actions : [],
                              trailing: edge == .trailing ? group.actions : [])
            self.openRow = next
            if group.performsFirstActionWithFullSwipe, abs(distance) >= max(96, event.width * 0.55),
               let first = group.actions.first {
                self.perform(first, from: cell, in: next)
            }
        }
        controls[row.ids.disclosure] = .tap { [weak self, weak cell] in
            guard let self, cell?.previewSwipeIDs?.gesture == id else { return }
            if self.openRow?.rowID == id {
                self.close()
            } else {
                self.openRow = Reveal(rowID: id, leading: row.leading?.actions ?? [], trailing: row.trailing?.actions ?? [])
            }
        }
        let disclosureWidth = min(40, size.width / 4)
        let actionSpace = size.width - 2 * disclosureWidth
        var leadingWidth = 0.0
        var trailingWidth = 0.0
        var actions: [PositionedElement] = []
        if let reveal {
            let edgeCount = reveal.leading.isEmpty || reveal.trailing.isEmpty ? 1.0 : 2.0
            let edgeSpace = actionSpace / edgeCount
            leadingWidth = min(edgeSpace, 88 * Double(reveal.leading.count))
            trailingWidth = min(edgeSpace, 88 * Double(reveal.trailing.count))
            for (edge, strip, width) in [(TableSwipeEdge.leading, reveal.leading, leadingWidth),
                                         (.trailing, reveal.trailing, trailingWidth)] where width > 0 {
                let actionWidth = width / Double(strip.count)
                let isLeftEdge = (edge == .leading) != isRightToLeft
                for (index, action) in strip.enumerated() {
                    let offset = Double(index) * actionWidth
                    let x = isLeftEdge ? offset : size.width - offset - actionWidth
                    let frame = CGRect(x: x, y: 0, width: actionWidth, height: size.height)
                    if !reveal.running {
                        controls[action.buttonID] = .tap { [weak self, weak cell, weak reveal] in
                            guard let cell, let reveal else { return }
                            self?.perform(action.value, from: cell, in: reveal)
                        }
                    }
                    actions.append(PositionedElement(frame: frame, element: try actionElement(
                        action, size: frame.size, enabled: !reveal.running)))
                }
            }
        }
        let disclosureX = isRightToLeft ? trailingWidth : size.width - trailingWidth - disclosureWidth
        let disclosureFrame = CGRect(x: disclosureX, y: 0, width: disclosureWidth, height: size.height)
        let label = reveal == nil ? "Show row actions" : "Hide row actions"
        let disclosure = Element.button(id: row.ids.disclosure, label: "…", enabled: true,
                                        accessibilityLabel: label, plain: true)
        let contentOffset = isRightToLeft ? trailingWidth - leadingWidth : leadingWidth - trailingWidth
        let shifted = PositionedElement(
            frame: CGRect(x: contentOffset, y: 0, width: size.width, height: size.height), element: content
        )
        let rowContent = Element.positioned(width: size.width, height: size.height,
                                            children: [shifted, PositionedElement(frame: disclosureFrame,
                                                                                   element: disclosure)] + actions)
        let surface = reveal == nil ? rowContent : .clip(spec: ShapeSpec(radius: 0, continuous: false), child: rowContent)
        return .gesture(id: id, spec: gesture, priority: .normal, child: surface)
    }

    private func perform(_ action: UIContextualAction, from cell: UITableViewCell, in reveal: Reveal) {
        guard openRow === reveal, cell.previewSwipeIDs?.gesture == reveal.rowID, !reveal.running else { return }
        reveal.running = true
        let finish: @MainActor @Sendable () -> Void = { [weak self, weak reveal] in
            guard let self, let reveal, self.openRow === reveal else { return }
            self.close()
        }
        action.handler(action, cell) { _ in
            // Both results end the swipe. Only the application changes its row data.
            if isOnPreviewMainExecutor() {
                MainActor.assumeIsolated { finish() }
            } else {
                schedulePreviewCallback(onMainExecutor: true) {
                    MainActor.assumeIsolated { finish() }
                }
            }
        }
    }

    private func actionElement(_ action: Action, size: CGSize, enabled: Bool) throws -> Element {
        let title = action.value.title.flatMap { $0.isEmpty ? nil : $0 }
        let image = action.value.image
        var labels: [PositionedElement] = []
        if let image {
            let side = min(22, size.width, size.height / (title == nil ? 1 : 2))
            let frame = CGRect(x: (size.width - side) / 2, y: title == nil ? (size.height - side) / 2 : size.height / 2 - side,
                               width: side, height: side)
            let icon = Element.image(id: action.imageID, path: try PreviewBitmaps.resource(image.previewPath),
                                     resizable: true, aspectRatio: nil, contentMode: "fit")
            labels.append(PositionedElement(frame: frame, element: .accessibilityHidden(child: icon)))
        }
        if let title {
            let top = image == nil ? 0 : size.height / 2
            let frame = CGRect(x: 0, y: top, width: size.width, height: size.height - top)
            let text = Element.text(id: action.titleID, label: title, ink: [255, 255, 255],
                                    font: FontSpec(size: 13, name: nil, weight: nil),
                                    layout: TextLayoutSpec(lineLimit: 1))
            let centered = Element.frame(spec: FrameSpec(horizontal: .init(fixed: frame.width),
                                                         vertical: .init(fixed: frame.height),
                                                         horizontalAlignment: "center", verticalAlignment: "center"),
                                         child: .accessibilityHidden(child: text))
            labels.append(PositionedElement(frame: frame, element: centered))
        }
        let content = Element.positioned(width: size.width, height: size.height, children: labels)
        let name = title ?? (action.value.style == .destructive ? "Delete" : "Row action")
        let button = Element.buttonContent(id: action.buttonID, enabled: enabled, plain: true,
                                           accessibilityLabel: name, child: content)
        let background = action.value.backgroundColor ?? .clear
        return .background(id: action.backgroundID, rgba: background.rgba, child: button)
    }
}
#endif
