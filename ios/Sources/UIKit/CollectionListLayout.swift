#if os(WASI)
import Foundation

public struct UICollectionLayoutListConfiguration {
    public enum Appearance: Hashable { case plain, grouped, insetGrouped }
    public enum HeaderMode: Hashable { case none, supplementary }
    public enum FooterMode: Hashable { case none, supplementary }

    public private(set) var appearance: Appearance
    public var showsSeparators = true
    public var backgroundColor: UIColor?
    public var headerMode: HeaderMode = .none
    public var footerMode: FooterMode = .none
    public var headerTopPadding: CGFloat?

    public init(appearance: Appearance) { self.appearance = appearance }

    var previewBackgroundColor: UIColor {
        backgroundColor ?? (appearance == .plain ? .systemBackground : .systemGroupedBackground)
    }
}

extension UICollectionViewCompositionalLayout {
    @MainActor @preconcurrency
    public static func list(using configuration: UICollectionLayoutListConfiguration) -> UICollectionViewCompositionalLayout {
        let layout = UICollectionViewCompositionalLayout { _, environment in
            .list(using: configuration, layoutEnvironment: environment)
        }
        layout.listBackgroundColor = configuration.previewBackgroundColor
        return layout
    }
}

extension NSCollectionLayoutSection {
    @MainActor @preconcurrency
    public static func list(using configuration: UICollectionLayoutListConfiguration,
                            layoutEnvironment: any NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        let rowSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1),
                                             heightDimension: .estimated(CollectionListRow.minimumHeight))
        let item = NSCollectionLayoutItem(layoutSize: rowSize)
        let group = NSCollectionLayoutGroup.vertical(layoutSize: rowSize, subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        section.listConfiguration = configuration

        let grouped = configuration.appearance != .plain
        let inset = configuration.appearance == .insetGrouped
            ? min(20, layoutEnvironment.container.effectiveContentSize.width / 4) : 0
        let top = configuration.headerMode == .supplementary ? configuration.headerTopPadding : nil
        let topPadding = top.flatMap { $0.isFinite ? max(0, $0) : nil } ?? (grouped ? 10 : 0)
        section.contentInsets = NSDirectionalEdgeInsets(top: topPadding, leading: inset,
                                                       bottom: grouped ? 10 : 0, trailing: inset)
        let supplementarySize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(28))
        if configuration.headerMode == .supplementary {
            let header = NSCollectionLayoutBoundarySupplementaryItem(layoutSize: supplementarySize,
                elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)
            header.pinToVisibleBounds = !grouped
            header.zIndex = 1
            section.boundarySupplementaryItems.append(header)
        }
        if configuration.footerMode == .supplementary {
            let footer = NSCollectionLayoutBoundarySupplementaryItem(layoutSize: supplementarySize,
                elementKind: UICollectionView.elementKindSectionFooter, alignment: .bottom)
            section.boundarySupplementaryItems.append(footer)
        }
        return section
    }
}

struct CollectionListRow {
    static let minimumHeight: CGFloat = 44
    let showsSeparator: Bool
}

struct CollectionListSectionBackground {
    let frame: CGRect
    let rows: CGRect
    let configuration: UICollectionLayoutListConfiguration
}

@MainActor
final class CollectionListBackgrounds {
    private final class SectionView: UIView {
        let rows = UIView()

        required init() {
            super.init()
            isUserInteractionEnabled = false
            addSubview(rows)
        }

        func apply(_ background: CollectionListSectionBackground, over collectionColor: UIColor?) {
            let configuration = background.configuration
            frame = background.frame
            let sectionColor = configuration.previewBackgroundColor
            backgroundColor = sectionColor === collectionColor ? nil : sectionColor
            rows.frame = background.rows.offsetBy(dx: -frame.minX, dy: -frame.minY)
            rows.backgroundColor = configuration.appearance == .plain ? nil : .secondarySystemGroupedBackground
            rows.layer.cornerRadius = configuration.appearance == .insetGrouped ? 10 : 0
        }
    }

    private var views: [Int: SectionView] = [:]

    func display(_ backgrounds: [Int: CollectionListSectionBackground], in collection: UICollectionView) {
        for index in Array(views.keys) where backgrounds[index] == nil {
            views.removeValue(forKey: index)?.removeFromSuperview()
        }
        for (index, background) in backgrounds {
            let view = views[index] ?? SectionView()
            view.apply(background, over: collection.backgroundColor)
            if view.superview == nil {
                views[index] = view
                collection.addSubview(view)
                collection.sendSubviewToBack(view)
            }
        }
    }
}
#endif
