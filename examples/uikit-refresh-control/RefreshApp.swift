import UIKit

@main
final class RefreshApp: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = RefreshScene.self
        return configuration
    }
}

private final class RefreshScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = RefreshController()
        self.window = window
        window.makeKeyAndVisible()
    }
}

@MainActor
private final class RefreshProbe {
    let control = UIRefreshControl()
    let status: UILabel
    private let name: String
    private(set) var started = 0
    private(set) var completed = 0

    init(_ name: String, y: CGFloat) {
        self.name = name
        status = UILabel(frame: CGRect(x: 20, y: y, width: 350, height: 28))
        updateStatus()
    }

    func attach(to scroll: UIScrollView, onCompletion: @escaping @MainActor () -> Void = {}) {
        scroll.refreshControl = control
        control.addAction(UIAction { [weak self] action in
            guard let self, let sender = action.sender as? UIRefreshControl else { return }
            precondition(sender === control && sender.isRefreshing)
            started += 1
            updateStatus()
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                completed += 1
                sender.endRefreshing()
                updateStatus()
                onCompletion()
            }
        }, for: .valueChanged)
    }

    func updateStatus() {
        let state = control.isRefreshing ? "refreshing" : "idle"
        status.text = "\(name): \(started) started, \(completed) completed, \(state)"
    }
}

private final class RefreshController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let table = UITableView(frame: CGRect(x: 20, y: 116, width: 350, height: 260), style: .plain)
    private let short = UIScrollView(frame: CGRect(x: 20, y: 446, width: 350, height: 132))
    private let tableProbe = RefreshProbe("Table", y: 52)
    private let shortProbe = RefreshProbe("Short", y: 410)
    private let offsetLabel = UILabel(frame: CGRect(x: 20, y: 82, width: 350, height: 28))

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        for label in [tableProbe.status, shortProbe.status, offsetLabel] { view.addSubview(label) }

        table.backgroundColor = .tertiarySystemGroupedBackground
        table.rowHeight = 44
        table.dataSource = self
        table.delegate = self
        tableProbe.attach(to: table) { [weak self] in self?.table.reloadData() }
        view.addSubview(table)
        scrollViewDidScroll(table)

        short.backgroundColor = .tertiarySystemGroupedBackground
        short.contentSize = CGSize(width: 350, height: 52)
        let label = UILabel(frame: CGRect(x: 12, y: 0, width: 300, height: 52))
        label.text = "Short content"
        short.addSubview(label)
        shortProbe.attach(to: short)
        view.addSubview(short)

        #if os(iOS)
        table.contentInsetAdjustmentBehavior = .never
        short.alwaysBounceVertical = true
        #endif

        let toggle = UIButton(type: .system)
        toggle.frame = CGRect(x: 20, y: 380, width: 176, height: 28)
        toggle.setTitle("Begin or end refresh", for: .normal)
        toggle.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if tableProbe.control.isRefreshing { tableProbe.control.endRefreshing() }
            else { tableProbe.control.beginRefreshing() }
            tableProbe.updateStatus()
        }, for: .touchUpInside)
        view.addSubview(toggle)

        let jump = UIButton(type: .system)
        jump.frame = CGRect(x: 196, y: 380, width: 174, height: 28)
        jump.setTitle("Jump table to 120", for: .normal)
        jump.addAction(UIAction { [weak self] _ in
            self?.table.setContentOffset(CGPoint(x: 0, y: 120), animated: false)
        }, for: .touchUpInside)
        view.addSubview(jump)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 18 }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "row") ?? UITableViewCell(style: .default, reuseIdentifier: "row")
        var content = cell.defaultContentConfiguration()
        content.text = "Row \(indexPath.row + 1), batch \(tableProbe.completed)"
        cell.contentConfiguration = content
        return cell
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        offsetLabel.text = "Table offset: \(Int(scrollView.contentOffset.y.rounded()))"
    }

    #if os(iOS)
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard ProcessInfo.processInfo.arguments.contains("--verify-refresh") else { return }
        let refresh = tableProbe.control
        precondition(table.refreshControl === refresh && short.refreshControl === shortProbe.control)
        precondition(!refresh.isRefreshing)
        refresh.beginRefreshing()
        precondition(refresh.isRefreshing && tableProbe.started == 0)
        refresh.endRefreshing()
        precondition(!refresh.isRefreshing && tableProbe.started == 0)
        refresh.beginRefreshing()
        refresh.sendActions(for: .valueChanged)
        precondition(tableProbe.started == 1 && tableProbe.completed == 0 && refresh.isRefreshing)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            precondition(tableProbe.started == 1 && tableProbe.completed == 1 && !refresh.isRefreshing)
            FileHandle.standardError.write(Data("PILOTCLAW_NATIVE_REFRESH_PASSED\n".utf8))
        }
    }
    #endif
}
