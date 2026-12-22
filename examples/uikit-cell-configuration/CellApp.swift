import SwiftUI
import UIKit

@main
final class CellApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        window.rootViewController = CellScreen()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

struct HostedCounter: View {
    @State private var count = 0

    var body: some View {
        Button("Hosted taps \(count)") { count += 1 }
    }
}

private final class CellScreen: UIViewController, UITableViewDataSource, UICollectionViewDataSource {
    private let table = UITableView(frame: CGRect(x: 20, y: 84, width: 280, height: 136), style: .plain)
    private let flow = UICollectionViewFlowLayout()
    private lazy var grid = UICollectionView(frame: CGRect(x: 20, y: 238, width: 280, height: 148), collectionViewLayout: flow)
    private let gridRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, Int> { cell, _, number in
        var configuration = UIListContentConfiguration.subtitleCell()
        configuration.text = "Grid item \(number)"
        configuration.secondaryText = "Registered"
        configuration.textProperties.font = .systemFont(ofSize: 15)
        cell.contentConfiguration = configuration
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        table.rowHeight = 64
        table.register(UITableViewCell.self, forCellReuseIdentifier: "Row")
        table.dataSource = self
        flow.itemSize = CGSize(width: 132, height: 61)
        grid.dataSource = self
        view.addSubview(table)
        view.addSubview(grid)

        let clear = UIButton(type: .system)
        clear.frame = CGRect(x: 20, y: 18, width: 139, height: 46)
        clear.setTitle("Clear content", for: .normal)
        clear.addAction(UIAction { [weak self] _ in
            self?.table.cellForRow(at: IndexPath(row: 0, section: 0))?.contentConfiguration = nil
        }, for: .touchUpInside)
        view.addSubview(clear)

        let jump = UIButton(type: .system)
        jump.frame = CGRect(x: 162, y: 18, width: 138, height: 46)
        jump.setTitle("Jump in grid", for: .normal)
        jump.addAction(UIAction { [weak self] _ in
            self?.grid.scrollToItem(at: IndexPath(item: 26, section: 0), at: .top, animated: false)
        }, for: .touchUpInside)
        view.addSubview(jump)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 2 }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Row", for: indexPath)
        if indexPath.row == 0 {
            cell.textLabel?.text = "Legacy title"
            var configuration = UIListContentConfiguration.subtitleCell()
            configuration.text = "List title"
            configuration.secondaryText = "List subtitle"
            cell.contentConfiguration = configuration
        } else {
            cell.textLabel?.text = nil
            cell.contentConfiguration = UIHostingConfiguration {
                HostedCounter()
            }
            .margins(.all, 8)
            .background { Color.gray.opacity(0.15) }
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { 44 }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        collectionView.dequeueConfiguredReusableCell(using: gridRegistration, for: indexPath, item: indexPath.item + 1)
    }
}
