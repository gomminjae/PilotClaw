import UIKit

@main
final class GlobalBoundariesApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        window.rootViewController = BoundariesScreen()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class BoundaryBanner: UICollectionReusableView {
    private let title = UILabel()
    var height: CGFloat? {
        didSet { setNeedsLayout() }
    }

    required override init(frame: CGRect) {
        super.init(frame: frame)
        title.translatesAutoresizingMaskIntoConstraints = false
        title.numberOfLines = 0
        title.font = .systemFont(ofSize: 14)
        addSubview(title)
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            title.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            title.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            title.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8)
        ])
    }

    required init?(coder: NSCoder) { nil }

    func configure(_ text: String, color: UIColor, height: CGFloat? = nil) {
        title.text = text
        backgroundColor = color
        self.height = height
    }

    override func preferredLayoutAttributesFitting(_ layoutAttributes: UICollectionViewLayoutAttributes)
        -> UICollectionViewLayoutAttributes {
        guard let height else { return super.preferredLayoutAttributesFitting(layoutAttributes) }
        layoutAttributes.size.height = height
        return layoutAttributes
    }
}

private final class BoundariesScreen: UIViewController, UICollectionViewDataSource {
    private static let header = "GlobalHeader"
    private static let footer = "GlobalFooter"
    private static let sectionTitle = "SectionTitle"
    private let viewport = CGRect(x: 12, y: 76, width: 296, height: 300)
    private lazy var collection = UICollectionView(frame: viewport, collectionViewLayout: makeLayout())
    private var expanded = false
    private let sectionLabel = "A section title that wraps across several lines at smaller widths"

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.addSubview(collection)
        collection.register(UICollectionViewListCell.self, forCellWithReuseIdentifier: "Row")
        for kind in [Self.header, Self.footer, Self.sectionTitle] {
            collection.register(BoundaryBanner.self, forSupplementaryViewOfKind: kind, withReuseIdentifier: "Banner")
        }
        collection.dataSource = self

        addButton("Expand", x: 12) { [weak self] in
            guard let self else { return }
            expanded = true
            let path = IndexPath(item: 0, section: 0)
            let header = collection.supplementaryView(forElementKind: Self.header, at: path) as? BoundaryBanner
            header?.height = 90
            collection.collectionViewLayout.invalidateLayout()
        }
        addButton("Narrow", x: 113) { [weak self] in
            self?.collection.frame.size.width = 176
        }
        addButton("End", x: 214) { [weak self] in
            guard let self else { return }
            collection.setContentOffset(CGPoint(x: 0, y: max(0, collection.contentSize.height - collection.bounds.height)),
                                        animated: false)
        }
    }

    private func makeLayout() -> UICollectionViewCompositionalLayout {
        let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(38))
        let item = NSCollectionLayoutItem(layoutSize: size)
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: size, subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        section.boundarySupplementaryItems = [boundary(Self.sectionTitle, alignment: .top)]

        let configuration = UICollectionViewCompositionalLayoutConfiguration()
        let header = boundary(Self.header, alignment: .top)
        header.pinToVisibleBounds = true
        header.zIndex = 3
        configuration.boundarySupplementaryItems = [header, boundary(Self.footer, alignment: .bottom)]
        configuration.interSectionSpacing = 8
        return UICollectionViewCompositionalLayout(section: section, configuration: configuration)
    }

    private func boundary(_ kind: String, alignment: NSRectAlignment) -> NSCollectionLayoutBoundarySupplementaryItem {
        NSCollectionLayoutBoundarySupplementaryItem(
            layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(20)),
            elementKind: kind, alignment: alignment
        )
    }

    func numberOfSections(in collectionView: UICollectionView) -> Int { 3 }
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { 12 }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "Row", for: indexPath)
        var configuration = UIListContentConfiguration.cell()
        configuration.text = "Row \(indexPath.section + 1).\(indexPath.item + 1)"
        cell.contentConfiguration = configuration
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String,
                        at indexPath: IndexPath) -> UICollectionReusableView {
        let view = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "Banner", for: indexPath)
        if let banner = view as? BoundaryBanner {
            switch kind {
            case Self.header:
                banner.configure("Entire collection", color: UIColor(red: 1, green: 0.75, blue: 0, alpha: 1),
                                 height: expanded ? 90 : 52)
            case Self.footer:
                banner.configure("End of collection", color: UIColor(red: 0, green: 1, blue: 0.75, alpha: 1), height: 54)
            default:
                banner.configure("Section \(indexPath.section + 1). \(sectionLabel)",
                                 color: UIColor(red: 0, green: 0.75, blue: 1, alpha: 1))
            }
        }
        return view
    }

    private func addButton(_ title: String, x: CGFloat, action: @escaping () -> Void) {
        let button = UIButton(type: .system)
        button.frame = CGRect(x: x, y: 16, width: 94, height: 44)
        button.setTitle(title, for: .normal)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        view.addSubview(button)
    }
}
