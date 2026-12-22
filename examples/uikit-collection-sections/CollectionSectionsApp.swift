import UIKit

@main
final class CollectionSectionsApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        window.rootViewController = CollectionSectionsScreen()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class Banner: UICollectionReusableView {
    private let label = UILabel()
    private(set) var wasReused = false

    required override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(label)
    }

    required init?(coder: NSCoder) { nil }

    func configure(title: String, color: UIColor) {
        label.text = title
        backgroundColor = color
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        wasReused = true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.insetBy(dx: 12, dy: 0)
    }
}

private final class CollectionSectionsScreen: UIViewController, UICollectionViewDelegateFlowLayout {
    private static let catalogHeader = "CatalogHeader"
    private static let catalogFooter = "CatalogFooter"
    private static let titleColor = UIColor(red: 0, green: 0.75, blue: 1, alpha: 1)
    private static let flowColor = UIColor(red: 0, green: 1, blue: 0.75, alpha: 1)
    private static let footerColor = UIColor(red: 1, green: 0.75, blue: 0, alpha: 1)

    private lazy var collection = UICollectionView(frame: CGRect(x: 12, y: 76, width: 296, height: 272),
                                                    collectionViewLayout: makeLayout())
    private let status = UILabel(frame: CGRect(x: 12, y: 355, width: 296, height: 46))
    private var dataSource: UICollectionViewDiffableDataSource<Int, Int>?
    private lazy var headerRegistration = UICollectionView.SupplementaryRegistration<Banner>(
        elementKind: Self.catalogHeader
    ) { [weak self] banner, _, path in
        banner.configure(title: "Catalog section \(path.section + 1)", color: Self.titleColor)
        self?.status.text = banner.wasReused ? "Reused header" : "Created header"
    }

    private let cellRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, Int> { cell, _, number in
        var configuration = cell.defaultContentConfiguration()
        configuration.text = "Item \(number)"
        cell.contentConfiguration = configuration
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.addSubview(collection)
        view.addSubview(status)
        collection.delegate = self

        for kind in [Self.catalogFooter, UICollectionView.elementKindSectionHeader, UICollectionView.elementKindSectionFooter] {
            collection.register(Banner.self, forSupplementaryViewOfKind: kind, withReuseIdentifier: "Banner")
        }
        let registration = cellRegistration
        let dataSource = UICollectionViewDiffableDataSource<Int, Int>(collectionView: collection) { collection, path, item in
            collection.dequeueConfiguredReusableCell(using: registration, for: path, item: item)
        }
        dataSource.supplementaryViewProvider = { [weak self] collection, kind, path in
            guard let self else { return nil }
            if kind == Self.catalogHeader {
                return collection.dequeueConfiguredReusableSupplementary(using: headerRegistration, for: path)
            }
            let view = collection.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "Banner", for: path)
            if let banner = view as? Banner {
                let isFlowHeader = kind == UICollectionView.elementKindSectionHeader
                banner.configure(title: isFlowHeader ? "Flow section \(path.section + 1)" : "Footer \(path.section + 1)",
                                 color: isFlowHeader ? Self.flowColor : Self.footerColor)
            }
            return view
        }
        self.dataSource = dataSource
        applySnapshot(sections: 7, itemsPerSection: 16)
        addButton("Jump", x: 12) { [weak self] in
            self?.collection.scrollToItem(at: IndexPath(item: 8, section: 4), at: .centeredVertically, animated: false)
        }
        addButton("Use flow", x: 113) { [weak self] in
            guard let self else { return }
            let flow = UICollectionViewFlowLayout()
            flow.itemSize = CGSize(width: 142, height: 38)
            flow.minimumLineSpacing = 4
            flow.sectionHeadersPinToVisibleBounds = true
            flow.headerReferenceSize = CGSize(width: 0, height: 28)
            flow.footerReferenceSize = CGSize(width: 0, height: 24)
            collection.setCollectionViewLayout(flow, animated: false)
            collection.setContentOffset(.zero, animated: false)
        }
        addButton("Reload", x: 214) { [weak self] in
            guard let self else { return }
            applySnapshot(sections: 1, itemsPerSection: 3)
            collection.setContentOffset(.zero, animated: false)
        }
    }

    private func applySnapshot(sections: Int, itemsPerSection: Int) {
        var snapshot = NSDiffableDataSourceSnapshot<Int, Int>()
        for section in 0..<sections {
            snapshot.appendSections([section])
            let number = section * 100 + 1
            snapshot.appendItems(Array(number..<(number + itemsPerSection)), toSection: section)
        }
        dataSource?.apply(snapshot, animatingDifferences: false)
    }

    private func makeLayout() -> UICollectionViewCompositionalLayout {
        let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(36))
        let item = NSCollectionLayoutItem(layoutSize: size)
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: size, subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        section.interGroupSpacing = 4
        let header = NSCollectionLayoutBoundarySupplementaryItem(
            layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(34)),
            elementKind: Self.catalogHeader, alignment: .top
        )
        header.pinToVisibleBounds = true
        header.zIndex = 2
        let footer = NSCollectionLayoutBoundarySupplementaryItem(
            layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(24)),
            elementKind: Self.catalogFooter, alignment: .bottom
        )
        section.boundarySupplementaryItems = [header, footer]
        return UICollectionViewCompositionalLayout(section: section)
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                        referenceSizeForHeaderInSection section: Int) -> CGSize {
        CGSize(width: 0, height: 36)
    }

    private func addButton(_ title: String, x: CGFloat, action: @escaping () -> Void) {
        let button = UIButton(type: .system)
        button.frame = CGRect(x: x, y: 16, width: 94, height: 44)
        button.setTitle(title, for: .normal)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        view.addSubview(button)
    }
}
