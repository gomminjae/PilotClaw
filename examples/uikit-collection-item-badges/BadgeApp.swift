import UIKit

@main
final class BadgeApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        window.rootViewController = BadgesScreen()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class ItemBadge: UICollectionReusableView {
    private let title = UILabel()

    required override init(frame: CGRect) {
        super.init(frame: frame)
        title.font = .systemFont(ofSize: 10)
        addSubview(title)
    }

    required init?(coder: NSCoder) { nil }

    func configure(_ text: String, color: UIColor) {
        title.text = text
        backgroundColor = color
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        title.frame = bounds
    }
}

private final class BadgesScreen: UIViewController, UICollectionViewDataSource {
    private static let upper = "ItemBadge"
    private static let lower = "ItemTag"
    private lazy var collection = UICollectionView(frame: CGRect(x: 12, y: 76, width: 296, height: 276),
                                                    collectionViewLayout: makeLayout())
    private let status = UILabel(frame: CGRect(x: 12, y: 358, width: 296, height: 40))

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.addSubview(collection)
        view.addSubview(status)
        collection.dataSource = self
        collection.register(UICollectionViewListCell.self, forCellWithReuseIdentifier: "Card")
        for kind in [Self.upper, Self.lower] {
            collection.register(ItemBadge.self, forSupplementaryViewOfKind: kind, withReuseIdentifier: "Badge")
        }

        let jump = UIButton(type: .system)
        jump.frame = CGRect(x: 12, y: 16, width: 160, height: 44)
        jump.setTitle("Jump to card", for: .normal)
        jump.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            let path = IndexPath(item: 30, section: 0)
            if collection.layoutAttributesForSupplementaryElement(ofKind: Self.upper, at: path) != nil {
                status.text = "Found offscreen badge"
            }
            collection.scrollToItem(at: path, at: .centeredVertically, animated: false)
        }, for: .touchUpInside)
        view.addSubview(jump)
    }

    private func makeLayout() -> UICollectionViewCompositionalLayout {
        let size = NSCollectionLayoutSize(widthDimension: .absolute(24), heightDimension: .absolute(20))
        let top = NSCollectionLayoutSupplementaryItem(
            layoutSize: size, elementKind: Self.upper,
            containerAnchor: NSCollectionLayoutAnchor(edges: [.top, .trailing], fractionalOffset: CGPoint(x: 0.5, y: -0.5))
        )
        top.zIndex = 2
        let bottom = NSCollectionLayoutSupplementaryItem(
            layoutSize: size, elementKind: Self.lower,
            containerAnchor: NSCollectionLayoutAnchor(edges: [.bottom, .trailing], absoluteOffset: CGPoint(x: 0, y: 6)),
            itemAnchor: NSCollectionLayoutAnchor(edges: [.top, .trailing])
        )
        bottom.zIndex = 3
        let card = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(40))
        let item = NSCollectionLayoutItem(layoutSize: card, supplementaryItems: [top, bottom])
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: card, subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        section.interGroupSpacing = 20
        section.contentInsets = NSDirectionalEdgeInsets(top: 20, leading: 12, bottom: 16, trailing: 20)
        return UICollectionViewCompositionalLayout(section: section)
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { 80 }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "Card", for: indexPath)
        var configuration = UIListContentConfiguration.cell()
        configuration.text = "Card \(indexPath.item + 1)"
        cell.contentConfiguration = configuration
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String,
                        at indexPath: IndexPath) -> UICollectionReusableView {
        let view = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "Badge", for: indexPath)
        if let badge = view as? ItemBadge {
            let isUpper = kind == Self.upper
            badge.configure("\(isUpper ? "Badge" : "Tag") \(indexPath.item + 1)",
                            color: isUpper ? UIColor(red: 0, green: 0.75, blue: 1, alpha: 1)
                                           : UIColor(red: 1, green: 0.75, blue: 0, alpha: 1))
        }
        return view
    }
}
