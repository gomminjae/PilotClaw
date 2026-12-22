import SwiftUI
import UIKit

@main
final class SelfSizingApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        window.rootViewController = SizingScreen()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private struct HostedDetails: View {
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(expanded ? "Hide details" : "Show details") { expanded.toggle() }
            if expanded {
                Text("Hosted details keep their state and need enough room for additional lines.")
                    .font(.body)
            }
        }
    }
}

private final class SizingScreen: UIViewController, UITableViewDataSource, UICollectionViewDataSource {
    private let table = UITableView(frame: CGRect(x: 12, y: 50, width: 296, height: 212), style: .plain)
    private lazy var grid = UICollectionView(frame: CGRect(x: 12, y: 266, width: 296, height: 142),
                                             collectionViewLayout: layout)
    private let detail = "A long title that wraps across several lines when the preview supplies a smaller width"
    private let index = IndexPath(item: 20, section: 0)

    private var layout: UICollectionViewCompositionalLayout {
        let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(36))
        let item = NSCollectionLayoutItem(layoutSize: size)
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: size, subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        section.interGroupSpacing = 4
        return UICollectionViewCompositionalLayout(section: section)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 36
        table.dataSource = self
        grid.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "Card")
        grid.dataSource = self
        view.addSubview(table)
        view.addSubview(grid)

        let narrow = UIButton(type: .system)
        narrow.frame = CGRect(x: 12, y: 0, width: 140, height: 48)
        narrow.setTitle("Narrow lists", for: .normal)
        narrow.addAction(UIAction { [weak self] _ in
            self?.table.frame.size.width = 178
            self?.grid.frame.size.width = 178
        }, for: .touchUpInside)
        view.addSubview(narrow)

        let jump = UIButton(type: .system)
        jump.frame = CGRect(x: 165, y: 0, width: 140, height: 48)
        jump.setTitle("Jump to card", for: .normal)
        jump.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            grid.scrollToItem(at: index, at: .top, animated: false)
        }, for: .touchUpInside)
        view.addSubview(jump)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 4 }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        switch indexPath.row {
        case 0:
            cell.contentConfiguration = UIHostingConfiguration { HostedDetails() }.margins(.all, 4)
        case 1:
            var content = UIListContentConfiguration.cell()
            content.text = detail
            content.textProperties.numberOfLines = 0
            cell.contentConfiguration = content
        case 2:
            let label = UILabel()
            label.numberOfLines = 0
            label.text = "Constraints keep their padding around a long label and set this cell's height."
            label.translatesAutoresizingMaskIntoConstraints = false
            cell.accessibilityLabel = "Auto Layout row"
            cell.contentView.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
                label.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -16),
                label.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 13),
                label.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -13)
            ])
        default:
            cell.textLabel?.text = "Last table row"
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { 40 }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "Card", for: indexPath)
        var content = UIListContentConfiguration.subtitleCell()
        content.text = "Card \(indexPath.item + 1)"
        content.secondaryText = indexPath.item.isMultiple(of: 2) ? detail : "Short"
        content.secondaryTextProperties.numberOfLines = 0
        cell.contentConfiguration = content
        return cell
    }
}
