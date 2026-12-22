import UIKit

@main
final class TableApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        window.rootViewController = TableController()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class TableController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let table = UITableView(frame: CGRect(x: 20, y: 86, width: 280, height: 288), style: .plain)
    private let selection = UILabel(frame: CGRect(x: 20, y: 6, width: 280, height: 30))
    private let reuseStatus = UILabel(frame: CGRect(x: 20, y: 382, width: 280, height: 26))
    private var sections = [4, 120]
    private var visibleCellRequests = 0
    private weak var firstCell: UITableViewCell?
    private var reusedFirstCell = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        selection.text = "Select a row"
        reuseStatus.text = "Cells requested 0"
        view.addSubview(selection)
        view.addSubview(reuseStatus)

        let jump = UIButton(type: .system)
        jump.frame = CGRect(x: 20, y: 40, width: 130, height: 40)
        jump.setTitle("Jump to row 50", for: .normal)
        jump.addAction(UIAction { [weak self] _ in
            self?.table.scrollToRow(at: IndexPath(row: 49, section: 1), at: .top, animated: false)
        }, for: .touchUpInside)
        view.addSubview(jump)

        let reload = UIButton(type: .system)
        reload.frame = CGRect(x: 160, y: 40, width: 140, height: 40)
        reload.setTitle("Reload short table", for: .normal)
        reload.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            sections = [2]
            selection.text = "Reloaded table"
            table.reloadData()
        }, for: .touchUpInside)
        view.addSubview(reload)

        table.rowHeight = 48
        table.register(UITableViewCell.self, forCellReuseIdentifier: "Row")
        table.dataSource = self
        table.delegate = self
        view.addSubview(table)
    }

    func numberOfSections(in tableView: UITableView) -> Int { sections.count }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { sections[section] }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Row", for: indexPath)
        visibleCellRequests += 1
        if visibleCellRequests == 1 { firstCell = cell }
        if cell === firstCell && indexPath != IndexPath(row: 0, section: 0) { reusedFirstCell = true }
        let suffix = reusedFirstCell ? " · Reused cell" : ""
        reuseStatus.text = "Cells requested \(visibleCellRequests)\(suffix)"
        cell.textLabel?.text = "Section \(indexPath.section + 1) row \(indexPath.row + 1)"
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        selection.text = "Selected \(indexPath.section + 1).\(indexPath.row + 1)"
    }
}
