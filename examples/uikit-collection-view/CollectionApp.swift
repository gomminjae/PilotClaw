import UIKit

@main
final class CollectionApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        window.rootViewController = GridController()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class GridCell: UICollectionViewCell {
    private let label = UILabel()

    func configure(_ text: String) {
        if label.superview == nil {
            contentView.backgroundColor = .tertiarySystemGroupedBackground
            contentView.addSubview(label)
            label.font = .systemFont(ofSize: 12)
        }
        accessibilityLabel = text
        label.text = text
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = contentView.bounds.insetBy(dx: 4, dy: 0)
    }
}

private final class GridController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    private let flow = UICollectionViewFlowLayout()
    private lazy var collection = UICollectionView(
        frame: CGRect(x: 20, y: 128, width: 280, height: 224), collectionViewLayout: flow
    )
    private let status = UILabel(frame: CGRect(x: 20, y: 8, width: 280, height: 30))
    private let requests = UILabel(frame: CGRect(x: 20, y: 367, width: 280, height: 30))
    private var counts = [6, 120]
    private var configuredCells = 0
    private weak var firstCell: GridCell?
    private var reused = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        status.text = "Browse the grid"
        view.addSubview(status)
        view.addSubview(requests)

        addButton("Jump to item 37", frame: CGRect(x: 20, y: 44, width: 136, height: 36)) { [weak self] in
            guard let self else { return }
            let position: UICollectionView.ScrollPosition = flow.scrollDirection == .vertical ? .top : .left
            collection.scrollToItem(at: IndexPath(item: 36, section: 1), at: position, animated: false)
        }
        addButton("Reload short grid", frame: CGRect(x: 162, y: 44, width: 138, height: 36)) { [weak self] in
            guard let self else { return }
            counts = [2]
            status.text = "Reloaded grid"
            collection.reloadData()
        }
        addButton("Switch scroll axis", frame: CGRect(x: 20, y: 84, width: 280, height: 36)) { [weak self] in
            guard let self else { return }
            flow.scrollDirection = flow.scrollDirection == .vertical ? .horizontal : .vertical
        }

        flow.itemSize = CGSize(width: 80, height: 64)
        flow.sectionInset = UIEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        collection.register(GridCell.self, forCellWithReuseIdentifier: "Grid")
        collection.dataSource = self
        collection.delegate = self
        view.addSubview(collection)
    }

    func numberOfSections(in collectionView: UICollectionView) -> Int { counts.count }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { counts[section] }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "Grid", for: indexPath)
        guard let item = cell as? GridCell else { return cell }
        configuredCells += 1
        if configuredCells == 1 { firstCell = item }
        if item === firstCell && indexPath != IndexPath(item: 0, section: 0) { reused = true }
        requests.text = "Items requested \(configuredCells)\(reused ? " · Reused cell" : "")"
        item.configure("Item \(indexPath.section + 1).\(indexPath.item + 1)")
        return item
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        status.text = "Selected \(indexPath.section + 1).\(indexPath.item + 1)"
    }

    private func addButton(_ title: String, frame: CGRect, action: @escaping () -> Void) {
        let button = UIButton(type: .system)
        button.frame = frame
        button.setTitle(title, for: .normal)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        view.addSubview(button)
    }
}
