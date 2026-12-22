import UIKit

@main
final class CollectionListApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        window.rootViewController = ListScreen()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class ListScreen: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    private let status = UILabel(frame: CGRect(x: 12, y: 48, width: 296, height: 32))
    private lazy var list = UICollectionView(frame: CGRect(x: 12, y: 88, width: 296, height: 320),
                                             collectionViewLayout: makeLayout())
    private var mixed = false
    private let lastPath = IndexPath(item: 19, section: 1)
    private let longTitle = "This multiline row grows to fit the text beside both accessories."

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        status.text = "Select a row"
        view.addSubview(status)
        view.addSubview(list)
        list.register(UICollectionViewListCell.self, forCellWithReuseIdentifier: "Row")
        for kind in [UICollectionView.elementKindSectionHeader, UICollectionView.elementKindSectionFooter] {
            list.register(UICollectionReusableView.self, forSupplementaryViewOfKind: kind, withReuseIdentifier: "Boundary")
        }
        list.dataSource = self
        list.delegate = self

        let style = UIButton(type: .system)
        style.frame = CGRect(x: 8, y: 0, width: 93, height: 44)
        style.setTitle("Mixed lists", for: .normal)
        style.addAction(UIAction { [weak self, weak style] _ in
            guard let self else { return }
            mixed.toggle()
            list.setCollectionViewLayout(makeLayout(), animated: false)
            list.setContentOffset(.zero, animated: false)
            style?.setTitle(mixed ? "Plain lists" : "Mixed lists", for: .normal)
        }, for: .touchUpInside)
        view.addSubview(style)

        let edit = UIButton(type: .system)
        edit.frame = CGRect(x: 112, y: 0, width: 106, height: 44)
        edit.setTitle("Edit list", for: .normal)
        edit.addAction(UIAction { [weak self, weak edit] _ in
            guard let self else { return }
            list.isEditing.toggle()
            edit?.setTitle(list.isEditing ? "Finish editing" : "Edit list", for: .normal)
        }, for: .touchUpInside)
        view.addSubview(edit)

        let jump = UIButton(type: .system)
        jump.frame = CGRect(x: 224, y: 0, width: 88, height: 44)
        jump.setTitle("Last row", for: .normal)
        jump.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            list.scrollToItem(at: lastPath, at: .bottom, animated: false)
        }, for: .touchUpInside)
        view.addSubview(jump)
    }

    private func makeLayout() -> UICollectionViewCompositionalLayout {
        guard mixed else { return .list(using: UICollectionLayoutListConfiguration(appearance: .plain)) }
        return UICollectionViewCompositionalLayout { section, environment in
            var configuration = UICollectionLayoutListConfiguration(appearance: section == 0 ? .grouped : .insetGrouped)
            configuration.showsSeparators = section != 0
            if section == 1 {
                configuration.backgroundColor = UIColor(red: 0.75, green: 0.875, blue: 1, alpha: 1)
                configuration.headerMode = .supplementary
                configuration.footerMode = .supplementary
                configuration.headerTopPadding = 14
            }
            return .list(using: configuration, layoutEnvironment: environment)
        }
    }

    func numberOfSections(in collectionView: UICollectionView) -> Int { 2 }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        section == 0 ? 2 : lastPath.item + 1
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "Row", for: path) as! UICollectionViewListCell
        var content = cell.defaultContentConfiguration()
        cell.accessories = []
        cell.accessibilityLabel = nil
        switch (path.section, path.item) {
        case (0, 0):
            content.text = "Open details"
            cell.accessories = [.disclosureIndicator(displayed: .whenNotEditing, options: .init(
                reservedLayoutWidth: .standard, tintColor: UIColor(red: 1, green: 0, blue: 1, alpha: 1)))]
        case (0, 1):
            content.text = "Completed"
            cell.accessories = [
                .checkmark(options: .init(reservedLayoutWidth: .custom(32),
                                         tintColor: UIColor(red: 0, green: 0.75, blue: 0, alpha: 1))),
                .disclosureIndicator(displayed: .whenEditing)
            ]
        case (1, 0):
            content.text = longTitle
            content.textProperties.numberOfLines = 0
            cell.accessibilityLabel = "Multiline row with accessories"
            cell.accessories = [.checkmark(options: .init(reservedLayoutWidth: .custom(75))), .disclosureIndicator()]
        case (1, 1):
            content.text = "Hidden checkmark"
            cell.accessories = [.checkmark(options: .init(isHidden: true))]
        case (1, 2):
            content.text = longTitle
            content.textProperties.numberOfLines = 0
            cell.accessibilityLabel = "Multiline row without accessories"
        default:
            content.text = "Item \(path.item + 1)"
        }
        cell.contentConfiguration = content
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String,
                        at path: IndexPath) -> UICollectionReusableView {
        let boundary = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "Boundary", for: path)
        let label = (boundary.subviews.first as? UILabel) ?? UILabel(frame: CGRect(x: 16, y: 0, width: 220, height: 28))
        label.text = kind == UICollectionView.elementKindSectionHeader ? "Inset group header" : "Inset group footer"
        if label.superview == nil { boundary.addSubview(label) }
        return boundary
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt path: IndexPath) {
        status.text = "Selected \(path.section + 1).\(path.item + 1)"
    }
}
