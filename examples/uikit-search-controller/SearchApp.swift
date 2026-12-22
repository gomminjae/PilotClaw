import UIKit

private let trailNames = ["Alpine Lake", "Alpine Ridge", "Cedar Loop", "River Walk"]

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
    private var results: [String] = []
    private let showsGrid: Bool
    private let search = UISearchController(searchResultsController: nil)
    private let status = UILabel()
    private let browse = UIButton(type: .system)
    private let lock = UIButton(type: .system)
    private let separateSearch = UIButton(type: .system)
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
        results = trailNames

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

        if !showsGrid {
            separateSearch.setTitle("Open separate search", for: .normal)
            separateSearch.addAction(UIAction { [weak self] _ in
                self?.navigationController?.pushViewController(TrailSearchScreen(), animated: true)
            }, for: .touchUpInside)
            view.addSubview(separateSearch)
        }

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
        separateSearch.frame = CGRect(x: area.minX, y: area.minY + 80, width: area.width, height: 40)
        let listTop: CGFloat = showsGrid ? 80 : 120
        list.frame = CGRect(x: area.minX, y: area.minY + listTop, width: area.width, height: max(0, area.height - listTop))
    }

    func updateSearchResults(for searchController: UISearchController) {
        let query = searchController.searchBar.text ?? ""
        results = query.isEmpty ? trailNames : trailNames.filter { $0.localizedCaseInsensitiveContains(query) }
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

private final class TrailSearchScreen: UIViewController, UISearchResultsUpdating {
    private let results = TrailResultsController()
    private lazy var search = UISearchController(searchResultsController: results)
    private let status = UILabel()
    private let lifecycle = UILabel()
    private let catalog = UIView()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Trail Finder"
        view.backgroundColor = .systemBackground
        search.searchBar.placeholder = "Search the catalog"
        search.searchResultsUpdater = self
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false

        status.text = "Browse the catalog"
        catalog.addSubview(status)
        catalog.addSubview(lifecycle)
        addButton("Prepare Cedar query") { [weak self] in self?.search.searchBar.text = "cedar" }
        addButton("Start automatic search") { [weak self] in
            self?.search.obscuresBackgroundDuringPresentation = false
            self?.search.automaticallyShowsSearchResultsController = true
            self?.search.isActive = true
        }
        addButton("Show suggested trails") { [weak self] in
            self?.search.showsSearchResultsController = true
            self?.search.isActive = true
        }
        addButton("Start with dimmed catalog") { [weak self] in
            self?.search.automaticallyShowsSearchResultsController = true
            self?.search.obscuresBackgroundDuringPresentation = true
            self?.search.isActive = true
        }
        view.addSubview(catalog)

        results.onSelect = { [weak self] trail in
            guard let self else { return }
            switch trail {
            case "Alpine Ridge":
                let detail = UIViewController()
                detail.title = trail
                detail.view.backgroundColor = .systemBackground
                navigationController?.pushViewController(detail, animated: true)
            case "Cedar Loop":
                search.isActive = false
                status.text = "Saved \(trail)"
            default:
                results.status.text = "Selected \(trail)"
            }
        }
        results.onDisappear = { [weak self] count in
            self?.lifecycle.text = "Results disappearances \(count)"
        }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let area = view.safeAreaLayoutGuide.layoutFrame.insetBy(dx: 16, dy: 0)
        let rowHeight: CGFloat = 40
        catalog.frame = CGRect(x: area.minX, y: area.minY, width: area.width,
                               height: rowHeight * CGFloat(catalog.subviews.count))
        for (index, row) in catalog.subviews.enumerated() {
            row.frame = CGRect(x: 0, y: CGFloat(index) * rowHeight, width: catalog.bounds.width, height: rowHeight)
        }
    }

    private func addButton(_ title: String, action: @escaping @MainActor () -> Void) {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        catalog.addSubview(button)
    }

    func updateSearchResults(for searchController: UISearchController) {
        let text = searchController.searchBar.text ?? ""
        results.apply(text.isEmpty ? trailNames : trailNames.filter { $0.localizedCaseInsensitiveContains(text) })
    }
}

private final class TrailResultsController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private var trails: [String] = []
    private let table = UITableView(frame: .zero, style: .plain)
    private let lifecycle = UILabel()
    private let hide = UIButton(type: .system)
    private var appearances = 0
    private var disappearances = 0
    let status = UILabel()
    var onSelect: ((String) -> Void)?
    var onDisappear: ((Int) -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        status.text = "Select a result"
        table.rowHeight = 44
        table.register(UITableViewCell.self, forCellReuseIdentifier: "Result")
        table.dataSource = self
        table.delegate = self
        hide.setTitle("Hide results", for: .normal)
        hide.addAction(UIAction { [weak self] _ in
            (self?.parent as? UISearchController)?.showsSearchResultsController = false
        }, for: .touchUpInside)
        for subview in [lifecycle, status, hide, table] { view.addSubview(subview) }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        appearances += 1
        let contained = (parent as? UISearchController)?.searchResultsController === self
        lifecycle.text = contained ? "Results appearances \(appearances)" : "Missing search parent"
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        disappearances += 1
        onDisappear?(disappearances)
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let area = view.safeAreaLayoutGuide.layoutFrame.insetBy(dx: 16, dy: 0)
        lifecycle.frame = CGRect(x: area.minX, y: area.minY, width: area.width, height: 32)
        status.frame = CGRect(x: area.minX, y: area.minY + 32, width: area.width, height: 32)
        hide.frame = CGRect(x: area.minX, y: area.minY + 64, width: area.width, height: 36)
        table.frame = CGRect(x: area.minX, y: area.minY + 100, width: area.width, height: max(0, area.height - 100))
    }

    func apply(_ trails: [String]) {
        self.trails = trails
        if isViewLoaded { table.reloadData() }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { trails.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Result", for: indexPath)
        var content = cell.defaultContentConfiguration()
        content.text = trails[indexPath.row]
        cell.contentConfiguration = content
        cell.accessibilityLabel = content.text
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        onSelect?(trails[indexPath.row])
    }
}
