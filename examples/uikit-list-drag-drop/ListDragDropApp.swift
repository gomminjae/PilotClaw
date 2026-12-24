import UIKit

@main
final class ListDragDropApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 380))
        window.rootViewController = Screen()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class Screen: UIViewController, UITableViewDataSource, UICollectionViewDataSource,
                            UITableViewDragDelegate, UITableViewDropDelegate, UICollectionViewDragDelegate, UICollectionViewDropDelegate {
    private let status = UILabel(frame: CGRect(x: 15, y: 14, width: 360, height: 35))
    private let table = UITableView(frame: CGRect(x: 12, y: 65, width: 168, height: 280), style: .plain)
    private let collection = UICollectionView(frame: CGRect(x: 202, y: 65, width: 176, height: 280),
        collectionViewLayout: UICollectionViewCompositionalLayout.list(using: .init(appearance: .plain)))
    private var rows = ["Apple", "Berry"]
    private var items = ["Carrot", "Dates"]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        status.text = "Ready"
        [status, table, collection].forEach(view.addSubview)
        table.register(UITableViewCell.self, forCellReuseIdentifier: "Row")
        table.dataSource = self
        table.dragInteractionEnabled = true
        table.dragDelegate = self
        table.dropDelegate = self
        collection.register(UICollectionViewListCell.self, forCellWithReuseIdentifier: "Item")
        collection.dataSource = self
        collection.dragInteractionEnabled = true
        collection.dragDelegate = self
        collection.dropDelegate = self
    }

    func tableView(_ view: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    func tableView(_ view: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = view.dequeueReusableCell(withIdentifier: "Row", for: path)
        cell.textLabel?.text = "Table \(rows[path.row])"
        return cell
    }

    func collectionView(_ view: UICollectionView, numberOfItemsInSection section: Int) -> Int { items.count }

    func collectionView(_ view: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        let cell = view.dequeueReusableCell(withReuseIdentifier: "Item", for: path) as! UICollectionViewListCell
        var content = cell.defaultContentConfiguration()
        content.text = "Collection \(items[path.item])"
        cell.contentConfiguration = content
        return cell
    }

    private func dragItem(_ text: String) -> UIDragItem {
        let item = UIDragItem(itemProvider: NSItemProvider(object: text as NSString))
        item.localObject = text
        return item
    }

    func tableView(_ view: UITableView, itemsForBeginning session: any UIDragSession, at path: IndexPath) -> [UIDragItem] {
        [dragItem(rows[path.row])]
    }

    func collectionView(_ view: UICollectionView, itemsForBeginning session: any UIDragSession, at path: IndexPath) -> [UIDragItem] {
        [dragItem(items[path.item])]
    }

    func tableView(_ view: UITableView, dragSessionWillBegin session: any UIDragSession) { status.text = "Dragging table" }
    func collectionView(_ view: UICollectionView, dragSessionWillBegin session: any UIDragSession) { status.text = "Dragging collection" }
    func tableView(_ view: UITableView, dragSessionDidEnd session: any UIDragSession) {
        if status.text == "Dragging table" { status.text = "Cancelled" }
    }
    func collectionView(_ view: UICollectionView, dragSessionDidEnd session: any UIDragSession) {
        if status.text == "Dragging collection" { status.text = "Cancelled" }
    }

    func collectionView(_ view: UICollectionView, dropSessionDidUpdate session: any UIDropSession,
                        withDestinationIndexPath destination: IndexPath?) -> UICollectionViewDropProposal {
        guard destination?.item != 1 else { return .init(operation: .forbidden) }
        return .init(operation: .copy, intent: .insertAtDestinationIndexPath)
    }

    func tableView(_ view: UITableView, dropSessionDidUpdate session: any UIDropSession,
                   withDestinationIndexPath destination: IndexPath?) -> UITableViewDropProposal {
        .init(operation: view.hasActiveDrag ? .move : .copy, intent: .insertAtDestinationIndexPath)
    }

    func tableView(_ view: UITableView, performDropWith coordinator: any UITableViewDropCoordinator) {
        guard let item = coordinator.items.first, let text = item.dragItem.localObject as? String else { return }
        let target = coordinator.destinationIndexPath ?? IndexPath(row: rows.count, section: 0)
        status.text = "Table drop \(target.row) from \(item.sourceIndexPath?.row.description ?? "other view")"
        if let source = item.sourceIndexPath, coordinator.proposal.operation == .move {
            guard source != target, target.row < rows.count else { return }
            view.performBatchUpdates({
                rows.insert(rows.remove(at: source.row), at: target.row)
                view.moveRow(at: source, to: target)
            })
        } else {
            view.performBatchUpdates({
                rows.insert(text, at: target.row)
                view.insertRows(at: [target], with: .automatic)
            })
        }
        coordinator.drop(item.dragItem, toRowAt: target)
    }

    func collectionView(_ view: UICollectionView, performDropWith coordinator: any UICollectionViewDropCoordinator) {
        guard let item = coordinator.items.first, let text = item.dragItem.localObject as? String else { return }
        let target = coordinator.destinationIndexPath ?? IndexPath(item: items.count, section: 0)
        status.text = "Collection drop \(target.item) from \(item.sourceIndexPath?.item.description ?? "other view")"
        view.performBatchUpdates({
            items.insert(text, at: target.item)
            view.insertItems(at: [target])
        })
        coordinator.drop(item.dragItem, toItemAt: target)
    }
}
