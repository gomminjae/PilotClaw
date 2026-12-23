import UIKit

@main
final class GroupedTablesApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        window.rootViewController = SettingsTables()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class SettingsTables: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let status = UILabel(frame: CGRect(x: 12, y: 372, width: 296, height: 38))
    private let grouped = UITableView(frame: CGRect(x: 12, y: 68, width: 138, height: 290), style: .grouped)
    private let inset = UITableView(frame: CGRect(x: 170, y: 68, width: 138, height: 290), style: .insetGrouped)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        for table in [grouped, inset] {
            table.rowHeight = UITableView.automaticDimension
            table.estimatedRowHeight = 44
            table.sectionHeaderTopPadding = 0
            table.register(UITableViewCell.self, forCellReuseIdentifier: "Setting")
            table.dataSource = self
            table.delegate = self
            view.addSubview(table)
        }
        view.addSubview(status)

        addButton("Next group", x: 12) { [weak self] in
            self?.inset.scrollToRow(at: IndexPath(row: 0, section: 1), at: .middle, animated: false)
        }
        addButton("Back to top", x: 170) { [weak self] in
            self?.inset.setContentOffset(.zero, animated: false)
        }
    }

    func numberOfSections(in tableView: UITableView) -> Int { 3 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 9 : 3
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        "\(prefix(for: tableView)) section \(section + 1)"
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "\(prefix(for: tableView)) footer \(section + 1)"
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat { 28 }
    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat { 28 }

    func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Setting", for: path)
        var content = cell.defaultContentConfiguration()
        content.text = title(for: tableView, path: path)
        content.textProperties.font = .systemFont(ofSize: 13)
        cell.contentConfiguration = content
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        status.text = "Selected \(title(for: tableView, path: path))"
    }

    private func prefix(for table: UITableView) -> String {
        table.style == .grouped ? "Grouped" : "Inset"
    }

    private func title(for table: UITableView, path: IndexPath) -> String {
        "\(prefix(for: table)) \(path.section + 1).\(path.row + 1)"
    }

    private func addButton(_ title: String, x: CGFloat, action: @escaping () -> Void) {
        let button = UIButton(type: .system)
        button.frame = CGRect(x: x, y: 12, width: 138, height: 46)
        button.setTitle(title, for: .normal)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        view.addSubview(button)
    }
}
