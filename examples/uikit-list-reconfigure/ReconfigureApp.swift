import SwiftUI
import UIKit

@main
final class ReconfigureApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        window.rootViewController = ReconfigureScreen()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private struct StatefulSetting: View {
    let title: String
    @State private var count = 0

    var body: some View {
        Button("\(title) \(count)") { count += 1 }
    }
}

private final class ReconfigureScreen: UIViewController, UITableViewDataSource {
    private let table = UITableView(frame: CGRect(x: 12, y: 74, width: 296, height: 130), style: .plain)
    private lazy var collection = UICollectionView(
        frame: CGRect(x: 12, y: 216, width: 296, height: 152),
        collectionViewLayout: UICollectionViewCompositionalLayout.list(using: .init(appearance: .plain))
    )
    private let status = UILabel(frame: CGRect(x: 12, y: 373, width: 296, height: 40))
    private let firstRow = IndexPath(row: 0, section: 0)
    private var changed = false
    private var collectionDataSource: UICollectionViewDiffableDataSource<Int, Int>?
    private lazy var registration = UICollectionView.CellRegistration<UICollectionViewListCell, Int> { [weak self] cell, _, item in
        if item == 1 {
            let title = self?.changed == true ? "Collection updated" : "Collection setting"
            cell.contentConfiguration = UIHostingConfiguration { StatefulSetting(title: title) }
        } else {
            var configuration = cell.defaultContentConfiguration()
            configuration.text = "Collection neighbor"
            cell.contentConfiguration = configuration
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.addSubview(table)
        view.addSubview(collection)
        view.addSubview(status)

        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 52
        table.register(UITableViewCell.self, forCellReuseIdentifier: "Setting")
        table.dataSource = self
        table.selectRow(at: firstRow, animated: false, scrollPosition: .none)

        let registration = self.registration
        let dataSource = UICollectionViewDiffableDataSource<Int, Int>(collectionView: collection) { collection, path, item in
            collection.dequeueConfiguredReusableCell(using: registration, for: path, item: item)
        }
        collectionDataSource = dataSource
        var snapshot = NSDiffableDataSourceSnapshot<Int, Int>()
        snapshot.appendSections([0])
        snapshot.appendItems([1, 2])
        dataSource.apply(snapshot, animatingDifferences: false)
        collection.selectItem(at: firstRow, animated: false, scrollPosition: [])

        let update = UIButton(type: .system)
        update.frame = CGRect(x: 12, y: 16, width: 296, height: 44)
        update.setTitle("Update settings", for: .normal)
        update.addAction(UIAction { [weak self] _ in self?.updateSettings() }, for: .touchUpInside)
        view.addSubview(update)
    }

    private func updateSettings() {
        guard let dataSource = collectionDataSource, !changed else { return }
        changed = true
        table.reconfigureRows(at: [firstRow])
        var snapshot = dataSource.snapshot()
        snapshot.moveItem(2, beforeItem: 1)
        snapshot.reconfigureItems([1])
        dataSource.apply(snapshot, animatingDifferences: false) { [weak self] in
            guard let self else { return }
            let tableSelected = table.indexPathForSelectedRow == firstRow
            let collectionSelected = collection.indexPathsForSelectedItems == [IndexPath(item: 1, section: 0)]
            status.text = tableSelected && collectionSelected ? "Both selections retained" : "Selection changed"
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 2 }

    func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Setting", for: path)
        if path == firstRow {
            let title = changed ? "Table updated" : "Table setting"
            cell.contentConfiguration = UIHostingConfiguration { StatefulSetting(title: title) }
        } else {
            var configuration = cell.defaultContentConfiguration()
            configuration.text = "Table neighbor"
            cell.contentConfiguration = configuration
        }
        return cell
    }
}
