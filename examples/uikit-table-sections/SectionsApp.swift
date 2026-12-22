import UIKit

@main
final class SectionsApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        window.rootViewController = SectionsScreen()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class SectionsScreen: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let table = UITableView(frame: CGRect(x: 12, y: 78, width: 296, height: 270), style: .plain)
    private let status = UILabel(frame: CGRect(x: 12, y: 350, width: 296, height: 54))
    private var sectionCount = 8
    private var headerInstances = Set<ObjectIdentifier>()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        table.rowHeight = 38
        table.sectionHeaderTopPadding = 0
        table.register(UITableViewCell.self, forCellReuseIdentifier: "Row")
        table.register(UITableViewHeaderFooterView.self, forHeaderFooterViewReuseIdentifier: "Header")
        table.dataSource = self
        table.delegate = self
        view.addSubview(table)
        view.addSubview(status)

        let start = UILabel(frame: CGRect(x: 0, y: 0, width: 296, height: 30))
        start.text = "Catalog introduction"
        start.backgroundColor = UIColor(red: 1, green: 0.75, blue: 0, alpha: 1)
        table.tableHeaderView = start

        let end = UILabel(frame: CGRect(x: 0, y: 0, width: 296, height: 34))
        end.text = "End of catalog"
        end.backgroundColor = UIColor(red: 0, green: 1, blue: 0.75, alpha: 1)
        table.tableFooterView = end

        addButton("Jump to section", x: 12, width: 140) { [weak self] in
            guard let self else { return }
            table.scrollToRow(at: IndexPath(row: 9, section: 4), at: .middle, animated: false)
        }
        addButton("Reload sections", x: 164, width: 144) { [weak self] in
            guard let self else { return }
            sectionCount = 1
            table.reloadData()
            table.setContentOffset(.zero, animated: false)
            status.text = "Reloaded one section"
        }
    }

    private func addButton(_ title: String, x: CGFloat, width: CGFloat, action: @escaping () -> Void) {
        let button = UIButton(type: .system)
        button.frame = CGRect(x: x, y: 18, width: width, height: 44)
        button.setTitle(title, for: .normal)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        view.addSubview(button)
    }

    func numberOfSections(in tableView: UITableView) -> Int { sectionCount }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sectionCount == 1 ? 2 : 16
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Row", for: indexPath)
        cell.textLabel?.text = "Row \(indexPath.section + 1).\(indexPath.row + 1)"
        return cell
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "Standard header" : nil
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "Section \(section + 1) footer"
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard section > 0, let header = tableView.dequeueReusableHeaderFooterView(withIdentifier: "Header") else {
            return nil
        }
        var configuration = header.defaultContentConfiguration()
        configuration.text = "Custom section \(section + 1)"
        header.contentConfiguration = configuration
        header.backgroundColor = UIColor(red: 0, green: 0.75, blue: 1, alpha: 1)
        let fresh = headerInstances.insert(ObjectIdentifier(header)).inserted
        status.text = fresh ? "Created header" : "Reused header"
        return header
    }

    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat { 28 }
}
