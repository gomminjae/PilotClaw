#if os(WASI)
import Foundation

@MainActor
public protocol UITableViewDragDelegate: AnyObject {
    func tableView(_ view: UITableView, itemsForBeginning session: any UIDragSession, at indexPath: IndexPath) -> [UIDragItem]
    func tableView(_ view: UITableView, dragSessionWillBegin session: any UIDragSession)
    func tableView(_ view: UITableView, dragSessionDidEnd session: any UIDragSession)
    func tableView(_ view: UITableView, dragSessionAllowsMoveOperation session: any UIDragSession) -> Bool
}

extension UITableViewDragDelegate {
    public func tableView(_ view: UITableView, dragSessionWillBegin session: any UIDragSession) {}
    public func tableView(_ view: UITableView, dragSessionDidEnd session: any UIDragSession) {}
    public func tableView(_ view: UITableView, dragSessionAllowsMoveOperation session: any UIDragSession) -> Bool { true }
}

@MainActor
public protocol UITableViewDropDelegate: AnyObject {
    func tableView(_ view: UITableView, performDropWith coordinator: any UITableViewDropCoordinator)
    func tableView(_ view: UITableView, canHandle session: any UIDropSession) -> Bool
    func tableView(_ view: UITableView, dropSessionDidEnter session: any UIDropSession)
    func tableView(_ view: UITableView, dropSessionDidUpdate session: any UIDropSession,
                withDestinationIndexPath destination: IndexPath?) -> UITableViewDropProposal
    func tableView(_ view: UITableView, dropSessionDidExit session: any UIDropSession)
    func tableView(_ view: UITableView, dropSessionDidEnd session: any UIDropSession)
}

extension UITableViewDropDelegate {
    public func tableView(_ view: UITableView, canHandle session: any UIDropSession) -> Bool { true }
    public func tableView(_ view: UITableView, dropSessionDidEnter session: any UIDropSession) {}
    public func tableView(_ view: UITableView, dropSessionDidUpdate session: any UIDropSession,
                       withDestinationIndexPath destination: IndexPath?) -> UITableViewDropProposal {
        UITableViewDropProposal(operation: .copy)
    }
    public func tableView(_ view: UITableView, dropSessionDidExit session: any UIDropSession) {}
    public func tableView(_ view: UITableView, dropSessionDidEnd session: any UIDropSession) {}
}

public enum UITableViewDropIntent: Int, Sendable {
    case unspecified, insertAtDestinationIndexPath, insertIntoDestinationIndexPath, automatic
}

open class UITableViewDropProposal: UIDropProposal {
    public let intent: UITableViewDropIntent

    public init(operation: UIDropOperation, intent: UITableViewDropIntent) {
        self.intent = intent
        super.init(operation: operation)
    }

    public override convenience init(operation: UIDropOperation) {
        self.init(operation: operation, intent: .unspecified)
    }
}

@MainActor
public protocol UITableViewDropItem: AnyObject {
    var dragItem: UIDragItem { get }
    var sourceIndexPath: IndexPath? { get }
    var previewSize: CGSize { get }
}

@MainActor
public protocol UITableViewDropCoordinator: AnyObject {
    var items: [any UITableViewDropItem] { get }
    var destinationIndexPath: IndexPath? { get }
    var proposal: UITableViewDropProposal { get }
    var session: any UIDropSession { get }

    @discardableResult
    func drop(_ dragItem: UIDragItem, toRowAt indexPath: IndexPath) -> any UIDragAnimating
    @discardableResult
    func drop(_ dragItem: UIDragItem, intoRowAt indexPath: IndexPath, rect: CGRect) -> any UIDragAnimating
}

@MainActor
private final class RowDropCoordinator: UITableViewDropCoordinator {
    let items: [any UITableViewDropItem]
    let destinationIndexPath: IndexPath?
    let proposal: UITableViewDropProposal
    let session: any UIDropSession
    private let animation = ListDropAnimation()

    init(items: [ListDropItem], destination: IndexPath?, proposal: UITableViewDropProposal, session: any UIDropSession) {
        self.items = items
        destinationIndexPath = destination
        self.proposal = proposal
        self.session = session
    }

    func drop(_ dragItem: UIDragItem, toRowAt indexPath: IndexPath) -> any UIDragAnimating { animation }
    func drop(_ dragItem: UIDragItem, intoRowAt indexPath: IndexPath, rect: CGRect) -> any UIDragAnimating { animation }
    func finish() { animation.finish() }
}

@MainActor
public protocol UICollectionViewDragDelegate: AnyObject {
    func collectionView(_ view: UICollectionView, itemsForBeginning session: any UIDragSession, at indexPath: IndexPath) -> [UIDragItem]
    func collectionView(_ view: UICollectionView, dragSessionWillBegin session: any UIDragSession)
    func collectionView(_ view: UICollectionView, dragSessionDidEnd session: any UIDragSession)
    func collectionView(_ view: UICollectionView, dragSessionAllowsMoveOperation session: any UIDragSession) -> Bool
}

extension UICollectionViewDragDelegate {
    public func collectionView(_ view: UICollectionView, dragSessionWillBegin session: any UIDragSession) {}
    public func collectionView(_ view: UICollectionView, dragSessionDidEnd session: any UIDragSession) {}
    public func collectionView(_ view: UICollectionView, dragSessionAllowsMoveOperation session: any UIDragSession) -> Bool { true }
}

@MainActor
public protocol UICollectionViewDropDelegate: AnyObject {
    func collectionView(_ view: UICollectionView, performDropWith coordinator: any UICollectionViewDropCoordinator)
    func collectionView(_ view: UICollectionView, canHandle session: any UIDropSession) -> Bool
    func collectionView(_ view: UICollectionView, dropSessionDidEnter session: any UIDropSession)
    func collectionView(_ view: UICollectionView, dropSessionDidUpdate session: any UIDropSession,
                withDestinationIndexPath destination: IndexPath?) -> UICollectionViewDropProposal
    func collectionView(_ view: UICollectionView, dropSessionDidExit session: any UIDropSession)
    func collectionView(_ view: UICollectionView, dropSessionDidEnd session: any UIDropSession)
}

extension UICollectionViewDropDelegate {
    public func collectionView(_ view: UICollectionView, canHandle session: any UIDropSession) -> Bool { true }
    public func collectionView(_ view: UICollectionView, dropSessionDidEnter session: any UIDropSession) {}
    public func collectionView(_ view: UICollectionView, dropSessionDidUpdate session: any UIDropSession,
                       withDestinationIndexPath destination: IndexPath?) -> UICollectionViewDropProposal {
        UICollectionViewDropProposal(operation: .copy)
    }
    public func collectionView(_ view: UICollectionView, dropSessionDidExit session: any UIDropSession) {}
    public func collectionView(_ view: UICollectionView, dropSessionDidEnd session: any UIDropSession) {}
}

public enum UICollectionViewDropIntent: Int, Sendable {
    case unspecified, insertAtDestinationIndexPath, insertIntoDestinationIndexPath
}

open class UICollectionViewDropProposal: UIDropProposal {
    public let intent: UICollectionViewDropIntent

    public init(operation: UIDropOperation, intent: UICollectionViewDropIntent) {
        self.intent = intent
        super.init(operation: operation)
    }

    public override convenience init(operation: UIDropOperation) {
        self.init(operation: operation, intent: .unspecified)
    }
}

@MainActor
public protocol UICollectionViewDropItem: AnyObject {
    var dragItem: UIDragItem { get }
    var sourceIndexPath: IndexPath? { get }
    var previewSize: CGSize { get }
}

@MainActor
public protocol UICollectionViewDropCoordinator: AnyObject {
    var items: [any UICollectionViewDropItem] { get }
    var destinationIndexPath: IndexPath? { get }
    var proposal: UICollectionViewDropProposal { get }
    var session: any UIDropSession { get }

    @discardableResult
    func drop(_ dragItem: UIDragItem, toItemAt indexPath: IndexPath) -> any UIDragAnimating
    @discardableResult
    func drop(_ dragItem: UIDragItem, intoItemAt indexPath: IndexPath, rect: CGRect) -> any UIDragAnimating
}

@MainActor
private final class ItemDropCoordinator: UICollectionViewDropCoordinator {
    let items: [any UICollectionViewDropItem]
    let destinationIndexPath: IndexPath?
    let proposal: UICollectionViewDropProposal
    let session: any UIDropSession
    private let animation = ListDropAnimation()

    init(items: [ListDropItem], destination: IndexPath?, proposal: UICollectionViewDropProposal, session: any UIDropSession) {
        self.items = items
        destinationIndexPath = destination
        self.proposal = proposal
        self.session = session
    }

    func drop(_ dragItem: UIDragItem, toItemAt indexPath: IndexPath) -> any UIDragAnimating { animation }
    func drop(_ dragItem: UIDragItem, intoItemAt indexPath: IndexPath, rect: CGRect) -> any UIDragAnimating { animation }
    func finish() { animation.finish() }
}

public enum UIViewAnimatingPosition: Int, Sendable { case end, start, current }

@MainActor
public protocol UIDragAnimating: AnyObject {
    func addAnimations(_ animations: @escaping () -> Void)
    func addCompletion(_ completion: @escaping (UIViewAnimatingPosition) -> Void)
}

@MainActor
private final class ListDropAnimation: UIDragAnimating {
    private var completions: [(UIViewAnimatingPosition) -> Void] = []
    private var finished = false

    func addAnimations(_ animations: @escaping () -> Void) { animations() }

    func addCompletion(_ completion: @escaping (UIViewAnimatingPosition) -> Void) {
        if finished { completion(.end) } else { completions.append(completion) }
    }

    func finish() {
        finished = true
        let callbacks = completions
        completions.removeAll()
        for complete in callbacks { complete(.end) }
    }
}

struct ListDragOrigin {
    weak var view: UIScrollView?
    let indexPath: IndexPath
    let revision: UInt
}

@MainActor
private final class ListDropItem: UITableViewDropItem, UICollectionViewDropItem {
    let dragItem: UIDragItem
    let sourceIndexPath: IndexPath?
    let previewSize = CGSize.zero

    init(_ dragItem: UIDragItem, sourceIndexPath: IndexPath?) {
        self.dragItem = dragItem
        self.sourceIndexPath = sourceIndexPath
    }
}

@MainActor
final class ListDragDrop: UIDragInteractionDelegate, UIDropInteractionDelegate {
    private(set) var hasActiveDrag = false
    private(set) var hasActiveDrop = false
    private lazy var drag = UIDragInteraction(delegate: self)
    private lazy var drop = UIDropInteraction(delegate: self)
    private var proposal: UIDropProposal?
    private var destination: IndexPath?
    private weak var tableViewDragDelegate: (any UITableViewDragDelegate)?
    private weak var tableViewDropDelegate: (any UITableViewDropDelegate)?
    private weak var collectionViewDragDelegate: (any UICollectionViewDragDelegate)?
    private weak var collectionViewDropDelegate: (any UICollectionViewDropDelegate)?

    func update(_ view: UIScrollView, dragEnabled: Bool, dropEnabled: Bool) {
        if dragEnabled {
            view.addInteraction(drag)
        } else if drag.view === view {
            view.removeInteraction(drag)
        }
        if dropEnabled {
            view.addInteraction(drop)
        } else if drop.view === view {
            view.removeInteraction(drop)
            hasActiveDrop = false
        }
    }

    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: any UIDragSession) -> [UIDragItem] {
        guard let session = session as? ViewDragSession else { return [] }
        if let view = interaction.view as? UITableView, let delegate = view.dragDelegate,
           let path = view.indexPathForRow(at: session.location(in: view)) {
            let revision = view.previewListRevision
            let items = delegate.tableView(view, itemsForBeginning: session, at: path)
            guard view.dragDelegate === delegate, view.previewListRevision == revision else { return [] }
            tableViewDragDelegate = delegate
            return record(items, path: path, revision: revision, in: view, session: session)
        }
        if let view = interaction.view as? UICollectionView, let delegate = view.dragDelegate,
           let path = view.indexPathForItem(at: session.location(in: view)) {
            let revision = view.previewListRevision
            let items = delegate.collectionView(view, itemsForBeginning: session, at: path)
            guard view.dragDelegate === delegate, view.previewListRevision == revision else { return [] }
            collectionViewDragDelegate = delegate
            return record(items, path: path, revision: revision, in: view, session: session)
        }
        return []
    }

    func dragInteraction(_ interaction: UIDragInteraction, sessionAllowsMoveOperation session: any UIDragSession) -> Bool {
        if let view = interaction.view as? UITableView { return tableViewDragDelegate?.tableView(view, dragSessionAllowsMoveOperation: session) ?? false }
        if let view = interaction.view as? UICollectionView { return collectionViewDragDelegate?.collectionView(view, dragSessionAllowsMoveOperation: session) ?? false }
        return false
    }

    func dragInteraction(_ interaction: UIDragInteraction, sessionWillBegin session: any UIDragSession) {
        hasActiveDrag = true
        if let view = interaction.view as? UITableView { tableViewDragDelegate?.tableView(view, dragSessionWillBegin: session) }
        if let view = interaction.view as? UICollectionView { collectionViewDragDelegate?.collectionView(view, dragSessionWillBegin: session) }
    }

    func dragInteraction(_ interaction: UIDragInteraction, session: any UIDragSession, didEndWith operation: UIDropOperation) {
        hasActiveDrag = false
        if let view = interaction.view as? UITableView { tableViewDragDelegate?.tableView(view, dragSessionDidEnd: session) }
        tableViewDragDelegate = nil
        if let view = interaction.view as? UICollectionView { collectionViewDragDelegate?.collectionView(view, dragSessionDidEnd: session) }
        collectionViewDragDelegate = nil
    }

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool {
        if let view = interaction.view as? UITableView { return view.dropDelegate?.tableView(view, canHandle: session) == true }
        if let view = interaction.view as? UICollectionView { return view.dropDelegate?.collectionView(view, canHandle: session) == true }
        return false
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: any UIDropSession) {
        hasActiveDrop = true
        if let view = interaction.view as? UITableView {
            tableViewDropDelegate = view.dropDelegate
            tableViewDropDelegate?.tableView(view, dropSessionDidEnter: session)
        }
        if let view = interaction.view as? UICollectionView {
            collectionViewDropDelegate = view.dropDelegate
            collectionViewDropDelegate?.collectionView(view, dropSessionDidEnter: session)
        }
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession) -> UIDropProposal {
        if let view = interaction.view as? UITableView, let delegate = tableViewDropDelegate, view.dropDelegate === delegate {
            let revision = view.previewListRevision
            let path = view.previewDropDestination(at: session.location(in: view))
            let update = delegate.tableView(view, dropSessionDidUpdate: session, withDestinationIndexPath: path)
            guard view.previewListRevision == revision, view.dropDelegate === delegate else { return UIDropProposal(operation: .cancel) }
            let result = path == nil ? UITableViewDropProposal(operation: update.operation) : update
            destination = path
            proposal = result
            return result
        }
        if let view = interaction.view as? UICollectionView, let delegate = collectionViewDropDelegate, view.dropDelegate === delegate {
            let revision = view.previewListRevision
            let path = view.indexPathForItem(at: session.location(in: view))
            let update = delegate.collectionView(view, dropSessionDidUpdate: session, withDestinationIndexPath: path)
            guard view.previewListRevision == revision, view.dropDelegate === delegate else { return UIDropProposal(operation: .cancel) }
            let result = path == nil ? UICollectionViewDropProposal(operation: update.operation) : update
            destination = path
            proposal = result
            return result
        }
        return UIDropProposal(operation: .cancel)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: any UIDropSession) {
        hasActiveDrop = false
        proposal = nil
        destination = nil
        if let view = interaction.view as? UITableView { tableViewDropDelegate?.tableView(view, dropSessionDidExit: session) }
        if let view = interaction.view as? UICollectionView { collectionViewDropDelegate?.collectionView(view, dropSessionDidExit: session) }
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: any UIDropSession) {
        hasActiveDrop = false
        if let view = interaction.view as? UITableView { tableViewDropDelegate?.tableView(view, dropSessionDidEnd: session) }
        tableViewDropDelegate = nil
        if let view = interaction.view as? UICollectionView { collectionViewDropDelegate?.collectionView(view, dropSessionDidEnd: session) }
        collectionViewDropDelegate = nil
        proposal = nil
        destination = nil
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
        guard let session = session as? ViewDragSession else { return }
        if let view = interaction.view as? UITableView, let delegate = tableViewDropDelegate,
           view.dropDelegate === delegate, let proposal = proposal as? UITableViewDropProposal {
            let coordinator = RowDropCoordinator(items: items(in: session, for: view, revision: view.previewListRevision),
                                                   destination: destination, proposal: proposal, session: session)
            delegate.tableView(view, performDropWith: coordinator)
            coordinator.finish()
        }
        if let view = interaction.view as? UICollectionView, let delegate = collectionViewDropDelegate,
           view.dropDelegate === delegate, let proposal = proposal as? UICollectionViewDropProposal {
            let coordinator = ItemDropCoordinator(items: items(in: session, for: view, revision: view.previewListRevision),
                                                   destination: destination, proposal: proposal, session: session)
            delegate.collectionView(view, performDropWith: coordinator)
            coordinator.finish()
        }
    }

    private func record(_ items: [UIDragItem], path: IndexPath, revision: UInt,
                        in view: UIScrollView, session: ViewDragSession) -> [UIDragItem] {
        for item in items {
            session.listOrigins[ObjectIdentifier(item)] = ListDragOrigin(view: view, indexPath: path, revision: revision)
        }
        return items
    }

    private func items(in session: ViewDragSession, for view: UIScrollView, revision: UInt) -> [ListDropItem] {
        session.items.map { item in
            let source = session.listOrigins[ObjectIdentifier(item)]
            let path = source?.view === view && source?.revision == revision ? source?.indexPath : nil
            return ListDropItem(item, sourceIndexPath: path)
        }
    }
}
#endif
