import UIKit

@main
final class TableSwipeApp: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Table Swipe Actions", sessionRole: connectingSceneSession.role)
        configuration.delegateClass = TableSwipeScene.self
        return configuration
    }
}

final class TableSwipeScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = TableSwipeController()
        self.window = window
        window.makeKeyAndVisible()
    }
}

private final class SwipeFixtureCell: UITableViewCell {
    private(set) var wasReused = false

    override func prepareForReuse() {
        super.prepareForReuse()
        wasReused = true
    }
}

private final class TableSwipeController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let table = UITableView(frame: CGRect(x: 18, y: 155, width: 354, height: 244), style: .plain)
    private let refreshStatus = UILabel(frame: CGRect(x: 18, y: 36, width: 354, height: 26))
    private let selection = UILabel(frame: CGRect(x: 18, y: 64, width: 354, height: 26))
    private let actionStatus = UILabel(frame: CGRect(x: 18, y: 91, width: 354, height: 26))
    private let reuse = UILabel(frame: CGRect(x: 18, y: 404, width: 354, height: 26))
    private var items = Array(1...32)
    private var selectionCount = 0
    private var actionCount = 0
    private var refreshCount = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        refreshStatus.text = "Refreshes: 0"
        view.addSubview(refreshStatus)
        selection.text = "Selected none (0)"
        actionStatus.text = "No actions (0)"
        reuse.text = "No cells reused"
        view.addSubview(selection)
        view.addSubview(actionStatus)
        view.addSubview(reuse)

        let reload = UIButton(type: .system)
        reload.frame = CGRect(x: 18, y: 120, width: 166, height: 32)
        reload.setTitle("Reload short table", for: .normal)
        reload.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            items = [101, 102]
            table.reloadData()
            updateSelection()
        }, for: .touchUpInside)
        view.addSubview(reload)

        table.rowHeight = 48
        table.sectionHeaderTopPadding = 0
        table.register(SwipeFixtureCell.self, forCellReuseIdentifier: "Row")
        table.dataSource = self
        table.delegate = self
        let refresh = UIRefreshControl()
        refresh.addAction(UIAction { [weak self, weak refresh] _ in
            guard let self else { return }
            refreshCount += 1
            refreshStatus.text = "Refreshes: \(refreshCount)"
            refresh?.endRefreshing()
        }, for: .valueChanged)
        table.refreshControl = refresh
        view.addSubview(table)

        let direction = UIButton(type: .system)
        direction.frame = CGRect(x: 194, y: 120, width: 178, height: 32)
        direction.setTitle("Use right-to-left", for: .normal)
        direction.addAction(UIAction { [weak self, weak direction] _ in
            guard let self else { return }
            let useRightToLeft = table.effectiveUserInterfaceLayoutDirection == .leftToRight
            table.semanticContentAttribute = useRightToLeft ? .forceRightToLeft : .forceLeftToRight
            direction?.setTitle(useRightToLeft ? "Use left-to-right" : "Use right-to-left", for: .normal)
        }, for: .touchUpInside)
        view.addSubview(direction)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Row", for: indexPath)
        if (cell as? SwipeFixtureCell)?.wasReused == true { reuse.text = "Reused a table cell" }
        cell.textLabel?.text = "Item \(items[indexPath.row])"
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        selectionCount += 1
        updateSelection()
    }

    func tableView(_ tableView: UITableView, leadingSwipeActionsConfigurationForRowAt path: IndexPath) -> UISwipeActionsConfiguration? {
        let item = items[path.row]
        guard item == 1 || item == 101 else { return nil }
        return UISwipeActionsConfiguration(actions: [action("Flag", item: item)])
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt path: IndexPath) -> UISwipeActionsConfiguration? {
        let item = items[path.row]
        switch item {
        case 2:
            return UISwipeActionsConfiguration(actions: [
                action("Delete", item: item, style: .destructive), action("Archive", item: item),
            ])
        case 3, 102:
            return UISwipeActionsConfiguration(actions: [])
        case 4:
            return revealOnly([action("Retry", item: item), action("Keep", item: item)])
        case 1:
            let archive = action("Archive", item: item)
            archive.backgroundColor = UIColor(red: 0.12, green: 0.32, blue: 0.65, alpha: 1)
            return revealOnly([archive, action("Delete", item: item, style: .destructive)])
        default:
            return revealOnly([action("Archive", item: item)])
        }
    }

    private func revealOnly(_ actions: [UIContextualAction]) -> UISwipeActionsConfiguration {
        let configuration = UISwipeActionsConfiguration(actions: actions)
        configuration.performsFirstActionWithFullSwipe = false
        return configuration
    }

    private func action(_ name: String, item: Int, style: UIContextualAction.Style = .normal) -> UIContextualAction {
        UIContextualAction(style: style, title: "\(name) \(item)") { [weak self] action, _, completion in
            guard let self, let title = action.title else {
                completion(false)
                return
            }
            actionCount += 1
            if name == "Retry" {
                let count = actionCount
                actionStatus.text = "Waiting for \(title) (\(count))"
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                    self?.actionStatus.text = "Cancelled \(title) (\(count))"
                    completion(false)
                }
                return
            }
            actionStatus.text = "Performed \(title) (\(actionCount))"
            if action.style == .destructive {
                items.removeAll { $0 == item }
                table.reloadData()
            }
            updateSelection()
            completion(true)
        }
    }

    private func updateSelection() {
        let selected = table.indexPathForSelectedRow.map { String(items[$0.row]) } ?? "none"
        selection.text = "Selected \(selected) (\(selectionCount))"
    }
}
