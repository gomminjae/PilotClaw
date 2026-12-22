import UIKit

@main
final class OutlineApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        window.rootViewController = OutlineController()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class OutlineCell: UICollectionViewCell {
    private let label = UILabel()
    private var level = 0

    func show(_ title: String, level: Int) {
        if label.superview == nil { contentView.addSubview(label) }
        self.level = level
        label.text = title
        accessibilityLabel = title
        contentView.backgroundColor = .tertiarySystemGroupedBackground
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let inset = CGFloat(12 + 16 * level)
        label.frame = CGRect(x: inset, y: 0, width: contentView.bounds.width - inset, height: contentView.bounds.height)
    }
}

private final class OutlineController: UIViewController, UICollectionViewDelegate {
    private typealias Tree = NSDiffableDataSourceSectionSnapshot<String>
    private typealias DataSource = UICollectionViewDiffableDataSource<String, String>
    private let flow = UICollectionViewFlowLayout()
    private lazy var collection = UICollectionView(frame: CGRect(x: 20, y: 96, width: 280, height: 310),
                                                   collectionViewLayout: flow)
    private let status = UILabel(frame: CGRect(x: 20, y: 8, width: 280, height: 34))
    private var source: DataSource?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        status.text = "Selection: None"
        view.addSubview(status)
        view.addSubview(collection)
        flow.itemSize = CGSize(width: 280, height: 36)
        flow.minimumLineSpacing = 4
        collection.register(OutlineCell.self, forCellWithReuseIdentifier: "Entry")
        collection.delegate = self

        let source = DataSource(collectionView: collection) { [weak self] collection, path, item in
            guard let self else { return nil }
            let cell = collection.dequeueReusableCell(withReuseIdentifier: "Entry", for: path)
            let section = self.source?.sectionIdentifier(for: path.section)
            let tree = section.flatMap { self.source?.snapshot(for: $0) }
            let level = tree?.level(of: item) ?? 0
            let expandable = self.isBranch(item)
            let title = expandable && tree?.isExpanded(item) == true ? "\(item) expanded" : item
            (cell as? OutlineCell)?.show(title, level: level)
            return cell
        }
        self.source = source

        var tree = Tree()
        tree.append(["Forest", "Ridge"])
        tree.append(["Cedar", "Pine"], to: "Forest")
        tree.append(["Needles"], to: "Pine")
        tree.append(["Viewpoint"], to: "Ridge")
        source.apply(tree, to: "Trails", animatingDifferences: false)
        var notes = Tree()
        notes.append(["Field notes"])
        source.apply(notes, to: "Notes", animatingDifferences: false)

        let update = UIButton(type: .system)
        update.frame = CGRect(x: 20, y: 46, width: 280, height: 40)
        update.setTitle("Insert a branch", for: .normal)
        update.addAction(UIAction { [weak self] _ in self?.insertBranch() }, for: .touchUpInside)
        view.addSubview(update)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let source, let item = source.itemIdentifier(for: indexPath),
              let section = source.sectionIdentifier(for: indexPath.section) else { return }
        if isBranch(item) {
            var tree = source.snapshot(for: section)
            if tree.isExpanded(item) { tree.collapse([item]) }
            else { tree.expand([item]) }
            source.apply(tree, to: section, animatingDifferences: false)
        }
        showSelection()
    }

    private func insertBranch() {
        guard let source else { return }
        var tree = source.snapshot(for: "Trails")
        guard !tree.contains("Birch") else { return }
        var inserted = Tree()
        inserted.append(["Birch"])
        inserted.append(["Bark"], to: "Birch")
        inserted.expand(["Birch"])
        tree.insert(inserted, before: "Cedar")
        source.apply(tree, to: "Trails", animatingDifferences: false) { [weak self] in self?.showSelection() }
    }

    private func isBranch(_ item: String) -> Bool {
        ["Forest", "Pine", "Ridge", "Birch"].contains(item)
    }

    private func showSelection() {
        let item = collection.indexPathsForSelectedItems?.first.flatMap { source?.itemIdentifier(for: $0) }
        status.text = "Selection: \(item ?? "None")"
    }
}
