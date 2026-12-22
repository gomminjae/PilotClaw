import UIKit

@main
final class SearchApp: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Trail Search", sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SearchScene.self
        return configuration
    }
}

final class SearchScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UINavigationController(rootViewController: TrailsScreen(showsGrid: false))
        self.window = window
        window.makeKeyAndVisible()
    }
}

private final class TrailsScreen: UIViewController, UISearchResultsUpdating, UITableViewDataSource, UITableViewDelegate,
    UICollectionViewDataSource, UICollectionViewDelegate {
    private let trails = ["Alpine Lake", "Alpine Ridge", "Cedar Loop", "River Walk"]
    private var results: [String] = []
    private let showsGrid: Bool
    private let search = UISearchController(searchResultsController: nil)
    private let status = UILabel()
    private let browse = UIButton(type: .system)
    private let lock = UIButton(type: .system)
    private let table = UITableView(frame: .zero, style: .plain)
    private lazy var grid: UICollectionView = {
        let layout = UICollectionViewFlowLayout()
        layout.itemSize = CGSize(width: 132, height: 52)
        return UICollectionView(frame: .zero, collectionViewLayout: layout)
    }()

    init(showsGrid: Bool) {
        self.showsGrid = showsGrid
        super.init(nibName: nil, bundle: nil)
        title = showsGrid ? "Trail Grid" : "Trails"
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        results = trails

        search.searchBar.placeholder = showsGrid ? "Find a grid trail" : "Find a trail"
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        navigationItem.hidesSearchBarWhenScrolling = false
        navigationItem.searchController = search

        status.text = "Select a trail"
        view.addSubview(status)
        browse.setTitle(showsGrid ? "Find cedar" : "Open trail grid", for: .normal)
        browse.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if showsGrid {
                search.searchBar.text = "cedar"
            } else {
                navigationController?.pushViewController(TrailsScreen(showsGrid: true), animated: true)
            }
        }, for: .touchUpInside)
        view.addSubview(browse)
        lock.setTitle("Disable search", for: .normal)
        lock.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            search.searchBar.isEnabled.toggle()
            lock.setTitle(search.searchBar.isEnabled ? "Disable search" : "Enable search", for: .normal)
        }, for: .touchUpInside)
        view.addSubview(lock)

        if showsGrid {
            grid.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "Trail")
            grid.dataSource = self
            grid.delegate = self
            view.addSubview(grid)
        } else {
            table.rowHeight = 44
            table.register(UITableViewCell.self, forCellReuseIdentifier: "Trail")
            table.dataSource = self
            table.delegate = self
            view.addSubview(table)
        }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let area = view.safeAreaLayoutGuide.layoutFrame.insetBy(dx: 16, dy: 0)
        let half = area.width / 2
        status.frame = CGRect(x: area.minX, y: area.minY, width: area.width, height: 36)
        browse.frame = CGRect(x: area.minX, y: area.minY + 36, width: half, height: 40)
        lock.frame = CGRect(x: area.midX, y: area.minY + 36, width: half, height: 40)
        let list: UIView = showsGrid ? grid : table
        list.frame = CGRect(x: area.minX, y: area.minY + 80, width: area.width, height: max(0, area.height - 80))
    }

    func updateSearchResults(for searchController: UISearchController) {
        let query = searchController.searchBar.text ?? ""
        results = query.isEmpty ? trails : trails.filter { $0.localizedCaseInsensitiveContains(query) }
        if showsGrid { grid.reloadData() } else { table.reloadData() }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { results.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Trail", for: indexPath)
        var content = cell.defaultContentConfiguration()
        content.text = results[indexPath.row]
        cell.contentConfiguration = content
        cell.accessibilityLabel = content.text
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let trail = results[indexPath.row]
        tableView.deselectRow(at: indexPath, animated: false)
        if trail == "Alpine Ridge" {
            let detail = UIViewController()
            detail.title = trail
            detail.view.backgroundColor = .systemBackground
            navigationController?.pushViewController(detail, animated: true)
        } else {
            status.text = "Selected \(trail)"
        }
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { results.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "Trail", for: indexPath)
        var content = UIListContentConfiguration.cell()
        content.text = results[indexPath.item]
        cell.contentConfiguration = content
        cell.accessibilityLabel = content.text
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        status.text = "Selected \(results[indexPath.item])"
    }
}
