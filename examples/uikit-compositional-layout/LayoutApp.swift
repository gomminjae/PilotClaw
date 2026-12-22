import UIKit

@main
final class LayoutApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        window.rootViewController = LayoutScreen()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class Tile: UICollectionViewCell {
    private let label = UILabel()

    func setTitle(_ title: String) {
        if label.superview == nil {
            contentView.backgroundColor = .tertiarySystemGroupedBackground
            label.font = .systemFont(ofSize: 13)
            contentView.addSubview(label)
        }
        label.text = title
        accessibilityLabel = title
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = contentView.bounds.insetBy(dx: 4, dy: 0)
    }
}

private final class LayoutScreen: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    private lazy var grid = UICollectionView(
        frame: CGRect(x: 20, y: 96, width: 280, height: 290), collectionViewLayout: Self.makeLayout()
    )
    private let status = UILabel(frame: CGRect(x: 20, y: 8, width: 280, height: 34))

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        status.text = "Compositional sections"
        view.addSubview(status)
        view.addSubview(grid)
        grid.register(Tile.self, forCellWithReuseIdentifier: "Tile")
        grid.dataSource = self
        grid.delegate = self

        let resize = UIButton(type: .system)
        resize.frame = CGRect(x: 20, y: 46, width: 132, height: 42)
        resize.setTitle("Change width", for: .normal)
        resize.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            grid.frame.size.width = grid.frame.width > 240 ? 200 : 280
        }, for: .touchUpInside)
        view.addSubview(resize)

        let jump = UIButton(type: .system)
        jump.frame = CGRect(x: 161, y: 46, width: 139, height: 42)
        jump.setTitle("Jump to tile 37", for: .normal)
        jump.addAction(UIAction { [weak self] _ in
            self?.grid.scrollToItem(at: IndexPath(item: 36, section: 1), at: .top, animated: false)
        }, for: .touchUpInside)
        view.addSubview(jump)
    }

    private static func makeLayout() -> UICollectionViewCompositionalLayout {
        let config = UICollectionViewCompositionalLayoutConfiguration()
        config.interSectionSpacing = 12
        return UICollectionViewCompositionalLayout(sectionProvider: { index, environment in
            let group: NSCollectionLayoutGroup
            if index == 0 {
                let item = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .fractionalWidth(1),
                                                                  heightDimension: .fractionalHeight(1)))
                let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(52))
                let columns = environment.container.effectiveContentSize.width >= 240 ? 2 : 1
                group = .horizontal(layoutSize: size, repeatingSubitem: item, count: columns)
                group.interItemSpacing = .fixed(12)
            } else {
                let tall = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .fractionalWidth(0.45),
                                                                  heightDimension: .fractionalHeight(1)))
                let short = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .fractionalWidth(1),
                                                                   heightDimension: .fractionalHeight(1)))
                let stack = NSCollectionLayoutGroup.vertical(
                    layoutSize: .init(widthDimension: .fractionalWidth(0.5), heightDimension: .fractionalHeight(1)),
                    repeatingSubitem: short, count: 2
                )
                stack.interItemSpacing = .fixed(8)
                group = .horizontal(layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(96)),
                                    subitems: [tall, stack])
                group.interItemSpacing = .fixed(8)
            }
            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = 10
            section.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)
            return section
        }, configuration: config)
    }

    func numberOfSections(in collectionView: UICollectionView) -> Int { 2 }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        section == 0 ? 2 : 60
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "Tile", for: indexPath)
        let title = indexPath.section == 0 ? "Filter \(indexPath.item + 1)" : "Tile \(indexPath.item + 1)"
        (cell as? Tile)?.setTitle(title)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        status.text = "Selected \(indexPath.section + 1).\(indexPath.item + 1)"
    }
}
