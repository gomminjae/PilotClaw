import UIKit

@main
final class ReorderApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 680))
        window.rootViewController = ReorderScreen()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class ReorderScreen: UIViewController, UITableViewDataSource, UITableViewDelegate, UICollectionViewDataSource {
    private let table = UITableView(frame: CGRect(x: 15, y: 68, width: 360, height: 225), style: .insetGrouped)
    private let list = UICollectionView(frame: CGRect(x: 15, y: 322, width: 360, height: 202),
        collectionViewLayout: UICollectionViewCompositionalLayout.list(using: .init(appearance: .plain)))
    private let grid = UICollectionView(frame: CGRect(x: 15, y: 566, width: 360, height: 66),
                                        collectionViewLayout: UICollectionViewFlowLayout())
    private let tableStatus = UILabel(frame: CGRect(x: 15, y: 39, width: 360, height: 28))
    private let listStatus = UILabel(frame: CGRect(x: 15, y: 294, width: 360, height: 28))
    private let gridStatus = UILabel(frame: CGRect(x: 15, y: 530, width: 360, height: 32))
    private var groups = [["A", "B", "C"], ["Locked"]]
    private var alphabet = ["A", "B", "C", "Locked"] + (1...12).map(String.init)
    private var numbers = ["1", "2", "3"]
    private var tableMoves = 0
    private var listMoves = 0
    private var pendingOrder: [String]?
    private var listData: UICollectionViewDiffableDataSource<Int, String>?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        tableStatus.text = "Table ABC (0)"
        listStatus.text = "List ABC (0)"
        gridStatus.text = "Grid 123"
        let edit = UIButton(type: .system)
        edit.frame = CGRect(x: 15, y: 0, width: 134, height: 42)
        edit.setTitle("Toggle editing", for: .normal)
        edit.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            table.setEditing(!table.isEditing, animated: false)
            list.isEditing = table.isEditing
        }, for: .touchUpInside)
        [edit, tableStatus, table, listStatus, list, gridStatus, grid].forEach(view.addSubview)

        table.register(UITableViewCell.self, forCellReuseIdentifier: "Row")
        table.allowsSelectionDuringEditing = true
        table.dataSource = self
        table.delegate = self
        configureDiffableList()
        configureGrid()
    }

    private func configureDiffableList() {
        let registration = UICollectionView.CellRegistration<UICollectionViewListCell, String> { cell, _, item in
            var content = cell.defaultContentConfiguration()
            content.text = "List \(item)"
            cell.contentConfiguration = content
            cell.accessories = [.reorder()]
        }
        let data = UICollectionViewDiffableDataSource<Int, String>(collectionView: list) { list, path, item in
            list.dequeueConfiguredReusableCell(using: registration, for: path, item: item)
        }
        data.reorderingHandlers.canReorderItem = { $0 != "Locked" }
        data.reorderingHandlers.willReorder = { [weak self] transaction in
            self?.pendingOrder = transaction.initialSnapshot.itemIdentifiers
        }
        data.reorderingHandlers.didReorder = { [weak self] transaction in
            guard let self, pendingOrder == alphabet, transaction.sectionTransactions.count == 1,
                  let order = alphabet.applying(transaction.difference),
                  order == transaction.finalSnapshot.itemIdentifiers,
                  listData?.snapshot().itemIdentifiers == order else {
                self?.listStatus.text = "Invalid reorder transaction"
                return
            }
            alphabet = order
            listMoves += 1
            listStatus.text = "List \(order.filter { ["A", "B", "C"].contains($0) }.joined()) (\(listMoves))"
        }
        listData = data
        var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
        snapshot.appendSections([0])
        snapshot.appendItems(alphabet, toSection: 0)
        data.apply(snapshot, animatingDifferences: false)
    }

    private func configureGrid() {
        if let flow = grid.collectionViewLayout as? UICollectionViewFlowLayout {
            flow.itemSize = CGSize(width: 102, height: 58)
        }
        grid.register(UICollectionViewListCell.self, forCellWithReuseIdentifier: "Grid")
        grid.dataSource = self
        #if os(WASI)
        let press = UILongPressGestureRecognizer(action: UIAction { [weak self] action in
            if let sender = action.sender as? UILongPressGestureRecognizer { self?.moveGrid(sender) }
        })
        #else
        let press = UILongPressGestureRecognizer(target: self, action: #selector(moveGrid(_:)))
        #endif
        press.minimumPressDuration = 0.22
        grid.addGestureRecognizer(press)
    }

    #if !os(WASI)
    @objc
    #endif
    private func moveGrid(_ recognizer: UILongPressGestureRecognizer) {
        let point = recognizer.location(in: grid)
        switch recognizer.state {
        case .began:
            if let indexPath = grid.indexPathForItem(at: point) { _ = grid.beginInteractiveMovementForItem(at: indexPath) }
        case .changed:
            grid.updateInteractiveMovementTargetPosition(point)
        case .ended:
            grid.endInteractiveMovement()
        case .cancelled, .failed:
            grid.cancelInteractiveMovement()
        default:
            break
        }
    }

    func numberOfSections(in tableView: UITableView) -> Int { groups.count }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { groups[section].count }

    func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Row", for: path)
        cell.textLabel?.text = "Table \(groups[path.section][path.row])"
        cell.showsReorderControl = true
        return cell
    }

    func tableView(_ tableView: UITableView, canMoveRowAt path: IndexPath) -> Bool { path.section == 0 }

    func tableView(_ tableView: UITableView, targetIndexPathForMoveFromRowAt source: IndexPath,
                   toProposedIndexPath proposed: IndexPath) -> IndexPath {
        proposed.section == source.section ? proposed : source
    }

    func tableView(_ tableView: UITableView, moveRowAt source: IndexPath, to destination: IndexPath) {
        let row = groups[source.section].remove(at: source.row)
        groups[destination.section].insert(row, at: destination.row)
        tableMoves += 1
        tableStatus.text = "Table \(groups[0].joined()) (\(tableMoves))"
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { numbers.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "Grid", for: path) as! UICollectionViewListCell
        var content = cell.defaultContentConfiguration()
        content.text = "Grid \(numbers[path.item])"
        cell.contentConfiguration = content
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, canMoveItemAt path: IndexPath) -> Bool { path.item < numbers.count }
    func collectionView(_ collectionView: UICollectionView, moveItemAt source: IndexPath, to destination: IndexPath) {
        let item = numbers.remove(at: source.item)
        numbers.insert(item, at: destination.item)
        gridStatus.text = "Grid \(numbers.joined())"
    }
}
