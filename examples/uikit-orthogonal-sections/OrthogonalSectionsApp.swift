import UIKit

@main
final class OrthogonalSectionsApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        window.rootViewController = OrthogonalSectionsScreen()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class LaneBadge: UICollectionReusableView {
    private let title = UILabel()

    required override init(frame: CGRect) {
        super.init(frame: frame)
        title.text = "Lane badge"
        title.font = .systemFont(ofSize: 10)
        backgroundColor = .systemGray4
        addSubview(title)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        title.frame = bounds
    }
}

private final class OrthogonalSectionsScreen: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    private static let badge = "LaneBadge"
    private let status = UILabel(frame: CGRect(x: 126, y: 380, width: 182, height: 36))
    private var laneItems = Array(1...36)
    private lazy var collection = UICollectionView(frame: CGRect(x: 12, y: 68, width: 296, height: 300),
                                                    collectionViewLayout: makeLayout())

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.addSubview(collection)
        view.addSubview(status)
        collection.register(UICollectionViewListCell.self, forCellWithReuseIdentifier: "Card")
        collection.register(LaneBadge.self, forSupplementaryViewOfKind: Self.badge, withReuseIdentifier: "Badge")
        collection.dataSource = self
        collection.delegate = self

        addButton("Back to lanes", x: 12) { [weak self] in
            self?.collection.setContentOffset(.zero, animated: false)
        }
        addButton("Jump to lane item", x: 164) { [weak self] in
            self?.collection.scrollToItem(at: IndexPath(item: 24, section: 0), at: [.left, .top], animated: false)
        }
        let edit = UIButton(type: .system)
        edit.frame = CGRect(x: 12, y: 378, width: 108, height: 42)
        edit.setTitle("Edit lane", for: .normal)
        edit.addAction(UIAction { [weak self] _ in self?.collection.isEditing.toggle() }, for: .touchUpInside)
        view.addSubview(edit)
    }

    private func makeLayout() -> UICollectionViewCompositionalLayout {
        UICollectionViewCompositionalLayout { sectionIndex, _ in
            let width: NSCollectionLayoutDimension
            let behavior: UICollectionLayoutSectionOrthogonalScrollingBehavior
            switch sectionIndex {
            case 0:
                width = .absolute(108)
                behavior = .continuous
            case 1:
                width = .absolute(144)
                behavior = .groupPagingCentered
            default:
                width = .fractionalWidth(1)
                behavior = .none
            }
            let height: CGFloat = sectionIndex < 2 ? 104 : 42
            let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .fractionalHeight(1))
            let groupSize = NSCollectionLayoutSize(widthDimension: width, heightDimension: .absolute(height))
            var badges: [NSCollectionLayoutSupplementaryItem] = []
            if sectionIndex == 0 {
                let badge = NSCollectionLayoutSupplementaryItem(
                    layoutSize: .init(widthDimension: .absolute(62), heightDimension: .absolute(18)),
                    elementKind: Self.badge, containerAnchor: NSCollectionLayoutAnchor(edges: [.top, .trailing])
                )
                badge.zIndex = 2
                badges.append(badge)
            }
            let item = NSCollectionLayoutItem(layoutSize: itemSize, supplementaryItems: badges)
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize, subitems: [item])
            let section = NSCollectionLayoutSection(group: group)
            section.contentInsets = .init(top: 10, leading: 8, bottom: 10, trailing: 8)
            section.interGroupSpacing = 12
            section.orthogonalScrollingBehavior = behavior
            return section
        }
    }

    func numberOfSections(in collectionView: UICollectionView) -> Int { 3 }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { 36 }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "Card", for: indexPath) as! UICollectionViewListCell
        var configuration = UIListContentConfiguration.cell()
        configuration.text = label(at: indexPath)
        cell.contentConfiguration = configuration
        cell.backgroundColor = .systemGray4
        cell.accessories = indexPath.section == 0 ? [.reorder()] : []
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String,
                        at indexPath: IndexPath) -> UICollectionReusableView {
        collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "Badge", for: indexPath)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        status.text = "Selected \(label(at: indexPath))"
    }

    func collectionView(_ collectionView: UICollectionView, canMoveItemAt path: IndexPath) -> Bool { path.section == 0 }

    func collectionView(_ collectionView: UICollectionView, moveItemAt source: IndexPath, to destination: IndexPath) {
        guard source.section == 0, destination.section == 0 else { return }
        let item = laneItems.remove(at: source.item)
        laneItems.insert(item, at: destination.item)
        status.text = "Moved \(item) to \(destination.item + 1)"
    }

    private func label(at path: IndexPath) -> String {
        let item = path.section == 0 ? laneItems[path.item] : path.item + 1
        return "Item \(path.section + 1).\(item)"
    }

    private func addButton(_ title: String, x: CGFloat, action: @escaping () -> Void) {
        let button = UIButton(type: .system)
        button.frame = CGRect(x: x, y: 16, width: 144, height: 44)
        button.setTitle(title, for: .normal)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        view.addSubview(button)
    }
}
