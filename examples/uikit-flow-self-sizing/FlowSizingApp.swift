import UIKit

@main
final class FlowSizingApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 450))
        window.rootViewController = FlowScreen()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class FlowScreen: UIViewController, UICollectionViewDataSource {
    private let layout = UICollectionViewFlowLayout()
    private lazy var collection = UICollectionView(frame: CGRect(x: 15, y: 60, width: 360, height: 366),
                                                    collectionViewLayout: layout)
    private var expanded = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        layout.sectionInset = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        layout.estimatedItemSize = CGSize(width: 96, height: 44)
        collection.register(FittedCard.self, forCellWithReuseIdentifier: "Card")
        collection.register(ConstrainedCard.self, forCellWithReuseIdentifier: "Constraints")
        collection.dataSource = self
        view.addSubview(collection)

        let grow = button("Grow first", x: 8) { [weak self] in
            guard let self else { return }
            expanded = true
            let path = IndexPath(item: 0, section: 0)
            (collection.cellForItem(at: path) as? FittedCard)?.fittingSize.width = 220
            layout.invalidateLayout()
        }
        let horizontal = button("Horizontal", x: 132) { [weak self] in
            guard let self else { return }
            layout.scrollDirection = .horizontal
            layout.estimatedItemSize = UICollectionViewFlowLayout.automaticSize
            collection.setContentOffset(.zero, animated: false)
        }
        let jump = button("Last item", x: 256) { [weak self] in
            guard let self else { return }
            collection.scrollToItem(at: IndexPath(item: 39, section: 0),
                                    at: layout.scrollDirection == .vertical ? .bottom : .right, animated: false)
        }
        [grow, horizontal, jump].forEach(view.addSubview)
    }

    private func button(_ title: String, x: CGFloat, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.frame = CGRect(x: x, y: 5, width: 120, height: 44)
        button.setTitle(title, for: .normal)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { 40 }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        if path.item == 3 {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "Constraints", for: path)
            cell.accessibilityLabel = "Constrained card"
            return cell
        }
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "Card", for: path) as! FittedCard
        cell.accessibilityLabel = "Card \(path.item + 1)"
        cell.label.text = cell.accessibilityLabel
        switch path.item {
        case 0: cell.fittingSize = CGSize(width: expanded ? 220 : 160, height: 64)
        case 1: cell.fittingSize = CGSize(width: 150, height: 100)
        case 2: cell.fittingSize = CGSize(width: 130, height: 42)
        default: cell.fittingSize = CGSize(width: 90, height: 50)
        }
        return cell
    }
}

private final class FittedCard: UICollectionViewCell {
    let label = UILabel()
    var fittingSize = CGSize.zero

    required override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 0.72, green: 0.80, blue: 0.92, alpha: 1)
        contentView.addSubview(label)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.insetBy(dx: 8, dy: 8)
    }

    override func preferredLayoutAttributesFitting(_ attributes: UICollectionViewLayoutAttributes)
        -> UICollectionViewLayoutAttributes {
        attributes.size = fittingSize
        return attributes
    }
}

private final class ConstrainedCard: UICollectionViewCell {
    required override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(red: 0.98, green: 0.87, blue: 0.58, alpha: 1)
        let label = UILabel()
        label.text = "Auto Layout"
        label.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            label.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            label.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
            label.widthAnchor.constraint(equalToConstant: 112),
            label.heightAnchor.constraint(equalToConstant: 42)
        ])
    }

    required init?(coder: NSCoder) { nil }
}
