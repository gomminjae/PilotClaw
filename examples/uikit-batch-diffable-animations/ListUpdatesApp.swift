import UIKit

@main
final class ListUpdatesApp: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = ListUpdatesScene.self
        return configuration
    }
}

final class ListUpdatesScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = ListUpdatesController()
        self.window = window
        window.makeKeyAndVisible()
    }
}

private final class UpdateTile: UICollectionViewCell {
    private let label = UILabel()

    func show(_ title: String, color: UIColor) {
        if label.superview == nil { contentView.addSubview(label) }
        contentView.backgroundColor = color
        label.text = title
        accessibilityLabel = title
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = contentView.bounds.insetBy(dx: 12, dy: 0)
    }
}

private final class ListUpdatesController: UIViewController, UITableViewDataSource, UICollectionViewDataSource {
    private typealias Snapshot = NSDiffableDataSourceSnapshot<String, String>
    private static let initial = ["A", "B", "C", "D", "E"]
    private let table = UITableView(frame: CGRect(x: 12, y: 118, width: 216, height: 226), style: .plain)
    private let grid = makeGrid(x: 248, y: 118, height: 226)
    private let diffTable = UITableView(frame: CGRect(x: 12, y: 362, width: 216, height: 176), style: .plain)
    private let diffGrid = makeGrid(x: 248, y: 362, height: 176)
    private let status = UILabel(frame: CGRect(x: 12, y: 78, width: 456, height: 28))
    private var rows = [initial, ["Trail"], ["Spare"], ["Archive"]]
    private var items = [initial, ["Trail"], ["Spare"], ["Archive"]]
    private var diffTableSource: UITableViewDiffableDataSource<String, String>!
    private var diffGridSource: UICollectionViewDiffableDataSource<String, String>!
    private var renamed = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        for list in [table, grid, diffTable, diffGrid] { view.addSubview(list) }
        for list in [table, diffTable] {
            list.rowHeight = 25
            list.separatorStyle = .none
            list.register(UITableViewCell.self, forCellReuseIdentifier: "Row")
        }
        table.dataSource = self
        grid.dataSource = self
        diffTableSource = UITableViewDiffableDataSource(tableView: diffTable) { [weak self] table, path, id in
            let title = self?.renamed == true && id == "D" ? "D updated" : id
            return Self.row(in: table, at: path, prefix: "Diff table", title: title)
        }
        diffGridSource = UICollectionViewDiffableDataSource(collectionView: diffGrid) { [weak self] grid, path, id in
            let title = self?.renamed == true && id == "D" ? "D updated" : id
            return Self.tile(in: grid, at: path, prefix: "Diff grid", title: title)
        }
        let initial = initialSnapshot()
        diffTableSource.apply(initial, animatingDifferences: false)
        diffGridSource.apply(initial, animatingDifferences: false)
        status.text = "Ready"
        view.addSubview(status)
        addButton("Apply batch", x: 12, y: 8) { $0.applyBatch() }
        addButton("Change sections", x: 248, y: 8) { $0.changeSections() }
        addButton("Apply animated snapshots", x: 12, y: 42) { $0.applySnapshots(animated: true) }
        addButton("Apply immediate snapshots", x: 248, y: 42) { $0.applySnapshots(animated: false) }
        addButton("Move across sections", x: 12, y: 545) { $0.moveAcrossSections() }
        addButton("Expand outline", x: 248, y: 545) { $0.expandOutline() }
    }

    private static func makeGrid(x: CGFloat, y: CGFloat, height: CGFloat) -> UICollectionView {
        let flow = UICollectionViewFlowLayout()
        flow.itemSize = CGSize(width: 216, height: 25)
        flow.minimumLineSpacing = 0
        flow.minimumInteritemSpacing = 0
        let view = UICollectionView(frame: CGRect(x: x, y: y, width: 216, height: height), collectionViewLayout: flow)
        view.register(UpdateTile.self, forCellWithReuseIdentifier: "Tile")
        return view
    }

    private func addButton(_ title: String, x: CGFloat, y: CGFloat, action: @escaping (ListUpdatesController) -> Void) {
        let button = UIButton(type: .system)
        button.frame = CGRect(x: x, y: y, width: 216, height: 32)
        button.setTitle(title, for: .normal)
        button.addAction(UIAction { [weak self] _ in
            if let self { action(self) }
        }, for: .touchUpInside)
        view.addSubview(button)
    }

    private static func color(_ title: String) -> UIColor {
        switch title {
        case "B": UIColor(red: 1, green: 0, blue: 0, alpha: 1)
        case "New": UIColor(red: 0, green: 1, blue: 0, alpha: 1)
        default: .systemBackground
        }
    }

    private static func row(in table: UITableView, at path: IndexPath, prefix: String, title: String) -> UITableViewCell {
        let cell = table.dequeueReusableCell(withIdentifier: "Row", for: path)
        cell.textLabel?.text = "\(prefix) \(title)"
        cell.contentView.backgroundColor = color(title)
        return cell
    }

    private static func tile(in grid: UICollectionView, at path: IndexPath, prefix: String, title: String) -> UICollectionViewCell {
        let cell = grid.dequeueReusableCell(withReuseIdentifier: "Tile", for: path)
        (cell as? UpdateTile)?.show("\(prefix) \(title)", color: color(title))
        return cell
    }

    func numberOfSections(in tableView: UITableView) -> Int { rows.count }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows[section].count }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        Self.row(in: tableView, at: indexPath, prefix: "Table", title: rows[indexPath.section][indexPath.row])
    }

    func numberOfSections(in collectionView: UICollectionView) -> Int { items.count }
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { items[section].count }
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        Self.tile(in: collectionView, at: indexPath, prefix: "Grid", title: items[indexPath.section][indexPath.item])
    }

    private func applyBatch() {
        guard rows[0] == Self.initial, items[0] == Self.initial, rows[1] == ["Trail"] else { return }
        let first = IndexPath(item: 0, section: 0)
        let deleted = IndexPath(item: 1, section: 0)
        let moved = IndexPath(item: 2, section: 0)
        let changed = IndexPath(item: 3, section: 0)
        let tableKeep = table.cellForRow(at: first)
        let gridKeep = grid.cellForItem(at: first)
        let next = ["C", "A", "D updated", "New", "E"]
        status.text = "Batch pending"
        var results: [Bool] = []
        let didFinish: (Bool) -> Void = { [weak self] finished in
            guard let self else { return }
            results.append(finished)
            guard results.count == 3 else { return }
            let retained = tableKeep.flatMap { self.table.indexPath(for: $0) }?.row == 1 &&
                gridKeep.flatMap { self.grid.indexPath(for: $0) }?.item == 1
            let selected = self.table.indexPathForSelectedRow == first && self.grid.indexPathsForSelectedItems?.first == first
            self.status.text = "Batch complete \(results.allSatisfy { $0 }) · retained \(retained) · selected \(selected)"
        }

        table.performBatchUpdates {
            rows[0] = next
            table.beginUpdates()
            table.insertRows(at: [changed], with: .automatic)
            table.moveRow(at: moved, to: first)
            table.endUpdates()
            table.deleteRows(at: [deleted], with: .automatic)
            table.reloadRows(at: [changed], with: .fade)
        } completion: { didFinish($0) }

        grid.performBatchUpdates {
            items[0] = next
            grid.performBatchUpdates {
                grid.moveItem(at: moved, to: first)
                grid.deleteItems(at: [deleted])
            } completion: { didFinish($0) }
            grid.insertItems(at: [changed])
            grid.reloadItems(at: [changed])
        } completion: { didFinish($0) }
    }

    private func changeSections() {
        guard rows[1] == ["Trail"], items[1] == ["Trail"] else { return }
        status.text = "Sections pending"
        table.performBatchUpdates {
            rows = [["Trail"], rows[0], ["Island"], ["History", "Notes"]]
            table.reloadSections(IndexSet(integer: 3), with: .fade)
            table.insertSections(IndexSet(integer: 2), with: .fade)
            table.moveSection(1, toSection: 0)
            table.deleteSections(IndexSet(integer: 2), with: .fade)
        }
        grid.performBatchUpdates {
            items = [["Trail"], items[0], ["Island"], ["History", "Notes"]]
            grid.deleteSections(IndexSet(integer: 2))
            grid.reloadSections(IndexSet(integer: 3))
            grid.moveSection(1, toSection: 0)
            grid.insertSections(IndexSet(integer: 2))
        } completion: { [weak self] finished in
            self?.status.text = "Sections complete \(finished)"
        }
    }

    private func moveAcrossSections() {
        guard rows[0] == ["Trail"], items[0] == ["Trail"], rows[1].first == "C" else { return }
        let source = IndexPath(item: 0, section: 1)
        let destination = IndexPath(item: 0, section: 0)
        status.text = "Move pending"
        table.performBatchUpdates {
            let row = rows[1].removeFirst()
            rows[0].insert(row, at: 0)
            table.moveRow(at: source, to: destination)
        }
        grid.performBatchUpdates {
            let item = items[1].removeFirst()
            items[0].insert(item, at: 0)
            grid.moveItem(at: source, to: destination)
        } completion: { [weak self] finished in
            guard let self else { return }
            let selected = table.indexPathForSelectedRow == destination && grid.indexPathsForSelectedItems?.first == destination
            status.text = "Move complete \(finished) · selected \(selected)"
        }
    }

    private func initialSnapshot() -> Snapshot {
        var value = Snapshot()
        value.appendSections(["Main"])
        value.appendItems(Self.initial, toSection: "Main")
        return value
    }

    private func applySnapshots(animated: Bool) {
        var next = initialSnapshot()
        if animated {
            next.deleteItems(["B"])
            next.moveItem("C", beforeItem: "A")
            next.insertItems(["New"], afterItem: "D")
            next.reloadItems(["D"])
        }
        renamed = animated
        status.text = "Snapshots pending"
        var completions = 0
        let didFinish = { [weak self] in
            guard let self else { return }
            completions += 1
            guard completions == 2 else { return }
            let tableID = self.diffTable.indexPathForSelectedRow.flatMap { self.diffTableSource.itemIdentifier(for: $0) } ?? "-"
            let gridID = self.diffGrid.indexPathsForSelectedItems?.first.flatMap { self.diffGridSource.itemIdentifier(for: $0) } ?? "-"
            self.status.text = "Snapshots complete · \(tableID) · \(gridID)"
        }
        diffTableSource.apply(next, animatingDifferences: animated, completion: didFinish)
        diffGridSource.apply(next, animatingDifferences: animated, completion: didFinish)
    }

    private func expandOutline() {
        var outline = diffGridSource.snapshot(for: "Main")
        guard !outline.items.contains("Child") else { return }
        outline.append(["Child"], to: "A")
        outline.expand(["A"])
        status.text = "Outline pending"
        Task { @MainActor in
            await diffGridSource.apply(outline, to: "Main", animatingDifferences: true)
            status.text = "Outline complete"
        }
    }
}
