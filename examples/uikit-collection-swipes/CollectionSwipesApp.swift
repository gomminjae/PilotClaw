import UIKit

@main
final class CollectionSwipesApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 450))
        window.rootViewController = CollectionsScreen()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class CollectionsScreen: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    private let status = UILabel(frame: CGRect(x: 16, y: 44, width: 350, height: 35))
    private lazy var collection = UICollectionView(frame: CGRect(x: 16, y: 84, width: 358, height: 350),
                                                    collectionViewLayout: makeLayout())
    private var items = Array(1...20)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        status.text = "Choose a collection row"
        let direction = UIButton(type: .system)
        direction.frame = CGRect(x: 16, y: 0, width: 142, height: 44)
        direction.setTitle("Mirror swipe edges", for: .normal)
        direction.addAction(UIAction { [weak self] _ in
            self?.collection.semanticContentAttribute = .forceRightToLeft
        }, for: .touchUpInside)
        view.addSubview(direction)
        view.addSubview(status)
        view.addSubview(collection)
        collection.register(UICollectionViewListCell.self, forCellWithReuseIdentifier: "Row")
        collection.dataSource = self
        collection.delegate = self
    }

    private func makeLayout() -> UICollectionViewCompositionalLayout {
        UICollectionViewCompositionalLayout { [weak self] index, environment in
            if index == 0 {
                let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(48))
                let item = NSCollectionLayoutItem(layoutSize: size)
                return NSCollectionLayoutSection(group: .vertical(layoutSize: size, subitems: [item]))
            }
            var configuration = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
            configuration.leadingSwipeActionsConfigurationProvider = { [weak self] path in
                guard let self, let id = item(at: path), id != 3 else { return nil }
                let action = UIContextualAction(style: .normal, title: "Flag \(id)") { [weak self] _, _, finish in
                    self?.status.text = "Flagged \(id)"
                    finish(true)
                }
                return UISwipeActionsConfiguration(actions: [action])
            }
            configuration.trailingSwipeActionsConfigurationProvider = { [weak self] path in
                guard let self, let id = item(at: path), id != 3 else { return nil }
                let action = UIContextualAction(style: .destructive, title: "Delete \(id)") { [weak self] _, _, finish in
                    guard let self, item(at: path) == id else { finish(false); return }
                    items.remove(at: path.item)
                    collection.deleteItems(at: [path])
                    status.text = "Deleted \(id)"
                    finish(true)
                }
                let actions = UISwipeActionsConfiguration(actions: [action])
                actions.performsFirstActionWithFullSwipe = id == 2
                return actions
            }
            return .list(using: configuration, layoutEnvironment: environment)
        }
    }

    private func item(at path: IndexPath) -> Int? {
        path.section == 1 && items.indices.contains(path.item) ? items[path.item] : nil
    }

    func numberOfSections(in collectionView: UICollectionView) -> Int { 2 }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        section == 0 ? 1 : items.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "Row", for: path) as! UICollectionViewListCell
        var content = cell.defaultContentConfiguration()
        content.text = item(at: path).map { "Collection item \($0)" } ?? "Grid item"
        cell.contentConfiguration = content
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt path: IndexPath) {
        status.text = item(at: path).map { "Selected \($0)" } ?? "Selected grid item"
    }
}
