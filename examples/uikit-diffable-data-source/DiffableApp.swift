import UIKit

@main
final class DiffableApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        window.rootViewController = DiffableController()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class TreeTile: UICollectionViewCell {
    private let label = UILabel()

    func show(_ title: String) {
        if label.superview == nil {
            contentView.backgroundColor = .tertiarySystemGroupedBackground
            contentView.addSubview(label)
        }
        accessibilityLabel = title
        label.text = title
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = contentView.bounds.insetBy(dx: 6, dy: 0)
    }
}

private final class DiffableController: UIViewController {
    private typealias Snapshot = NSDiffableDataSourceSnapshot<String, String>
    private let table = UITableView(frame: CGRect(x: 20, y: 90, width: 280, height: 130), style: .plain)
    private let flow = UICollectionViewFlowLayout()
    private lazy var grid = UICollectionView(frame: CGRect(x: 20, y: 242, width: 280, height: 150), collectionViewLayout: flow)
    private let status = UILabel(frame: CGRect(x: 20, y: 8, width: 280, height: 32))
    private var listData: UITableViewDiffableDataSource<String, String>?
    private var gridData: UICollectionViewDiffableDataSource<String, String>?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        status.text = "Initial snapshot"
        view.addSubview(status)
        view.addSubview(table)
        view.addSubview(grid)
        table.rowHeight = 40
        table.register(UITableViewCell.self, forCellReuseIdentifier: "Row")
        flow.itemSize = CGSize(width: 130, height: 50)
        grid.register(TreeTile.self, forCellWithReuseIdentifier: "Tile")

        listData = UITableViewDiffableDataSource(tableView: table) { table, path, tree in
            let cell = table.dequeueReusableCell(withIdentifier: "Row", for: path)
            cell.textLabel?.text = "List \(tree)"
            return cell
        }
        gridData = UICollectionViewDiffableDataSource(collectionView: grid) { grid, path, tree in
            let cell = grid.dequeueReusableCell(withReuseIdentifier: "Tile", for: path)
            (cell as? TreeTile)?.show("Grid \(tree)")
            return cell
        }
        var initial = Snapshot()
        initial.appendSections(["Trees"])
        initial.appendItems(["ash", "cedar", "pine"], toSection: "Trees")
        listData?.apply(initial, animatingDifferences: false)
        gridData?.apply(initial, animatingDifferences: false)

        let update = UIButton(type: .system)
        update.frame = CGRect(x: 20, y: 43, width: 280, height: 40)
        update.setTitle("Change both snapshots", for: .normal)
        update.addAction(UIAction { [weak self] _ in self?.changeSnapshot() }, for: .touchUpInside)
        view.addSubview(update)
    }

    private func changeSnapshot() {
        guard let listData, let gridData else { return }
        var next = listData.snapshot()
        guard next.indexOfItem("oak") == nil else { return }
        next.deleteItems(["cedar"])
        next.insertItems(["oak"], beforeItem: "ash")
        next.moveItem("pine", beforeItem: "ash")
        listData.apply(next, animatingDifferences: false)
        gridData.apply(next, animatingDifferences: false) { [weak self] in
            guard let self, let row = listData.indexPath(for: "ash")?.row else { return }
            let listItem = table.indexPathForSelectedRow.flatMap { listData.itemIdentifier(for: $0) } ?? "-"
            let gridItem = grid.indexPathsForSelectedItems?.first.flatMap { gridData.itemIdentifier(for: $0) } ?? "-"
            status.text = "Ash row \(row + 1) · List \(listItem) · Grid \(gridItem)"
        }
    }
}
