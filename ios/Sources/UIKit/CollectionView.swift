#if os(WASI)
import Foundation
import PilotClawRuntime

extension IndexPath {
    public init(item: Int, section: Int) { self.init(row: item, section: section) }
    public var item: Int { row }
}

public struct UIEdgeInsets: Equatable, Sendable {
    public var top: CGFloat
    public var left: CGFloat
    public var bottom: CGFloat
    public var right: CGFloat

    public init(top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) {
        self.top = top
        self.left = left
        self.bottom = bottom
        self.right = right
    }

    public static let zero = Self(top: 0, left: 0, bottom: 0, right: 0)
}

@MainActor
public protocol UICollectionViewDataSource: AnyObject {
    func numberOfSections(in collectionView: UICollectionView) -> Int
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell
    func collectionView(_ collectionView: UICollectionView, canMoveItemAt indexPath: IndexPath) -> Bool
    func collectionView(_ collectionView: UICollectionView, moveItemAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath)
    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind elementKind: String,
                        at indexPath: IndexPath) -> UICollectionReusableView
}

extension UICollectionViewDataSource {
    public func numberOfSections(in collectionView: UICollectionView) -> Int { 1 }
    public func collectionView(_ collectionView: UICollectionView, canMoveItemAt indexPath: IndexPath) -> Bool { true }
    public func collectionView(_ collectionView: UICollectionView, moveItemAt sourceIndexPath: IndexPath,
                               to destinationIndexPath: IndexPath) {
        collectionView.declinedPreviewMove = true
    }

    public func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind elementKind: String,
                               at indexPath: IndexPath) -> UICollectionReusableView {
        preconditionFailure("Provide a UICollectionReusableView for \(elementKind) at \(indexPath).")
    }
}

@MainActor
public protocol UICollectionViewDelegate: UIScrollViewDelegate {
    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath)
    func collectionView(_ collectionView: UICollectionView, targetIndexPathForMoveFromItemAt sourceIndexPath: IndexPath,
                        toProposedIndexPath proposedDestinationIndexPath: IndexPath) -> IndexPath
    func collectionView(_ collectionView: UICollectionView, targetIndexPathForMoveOfItemFromOriginalIndexPath originalIndexPath: IndexPath,
                        atCurrentIndexPath currentIndexPath: IndexPath, toProposedIndexPath proposedIndexPath: IndexPath) -> IndexPath
    func collectionView(_ collectionView: UICollectionView, willDisplaySupplementaryView view: UICollectionReusableView,
                        forElementKind elementKind: String, at indexPath: IndexPath)
    func collectionView(_ collectionView: UICollectionView, didEndDisplayingSupplementaryView view: UICollectionReusableView,
                        forElementOfKind elementKind: String, at indexPath: IndexPath)
}

extension UICollectionViewDelegate {
    public func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool { true }
    public func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {}
    public func collectionView(_ collectionView: UICollectionView, targetIndexPathForMoveFromItemAt sourceIndexPath: IndexPath,
                               toProposedIndexPath proposedDestinationIndexPath: IndexPath) -> IndexPath {
        proposedDestinationIndexPath
    }
    public func collectionView(_ collectionView: UICollectionView, targetIndexPathForMoveOfItemFromOriginalIndexPath originalIndexPath: IndexPath,
                               atCurrentIndexPath currentIndexPath: IndexPath, toProposedIndexPath proposedIndexPath: IndexPath) -> IndexPath {
        self.collectionView(collectionView, targetIndexPathForMoveFromItemAt: originalIndexPath,
                            toProposedIndexPath: proposedIndexPath)
    }
    public func collectionView(_ collectionView: UICollectionView, willDisplaySupplementaryView view: UICollectionReusableView,
                               forElementKind elementKind: String, at indexPath: IndexPath) {}
    public func collectionView(_ collectionView: UICollectionView, didEndDisplayingSupplementaryView view: UICollectionReusableView,
                               forElementOfKind elementKind: String, at indexPath: IndexPath) {}
}

@MainActor
open class UICollectionViewLayoutAttributes: NSObject {
    public let indexPath: IndexPath
    open private(set) var representedElementKind: String?
    open var zIndex = 0
    var estimatedDimensions: CollectionFittingDimensions = []
    open var frame = CGRect.zero
    open var size: CGSize {
        get { frame.size }
        set { frame.size = newValue }
    }

    public init(forCellWith indexPath: IndexPath) { self.indexPath = indexPath }

    public init(forSupplementaryViewOfKind elementKind: String, with indexPath: IndexPath) {
        self.indexPath = indexPath
        representedElementKind = elementKind
    }
}

@MainActor
open class UICollectionViewLayout: NSObject {
    public fileprivate(set) weak var collectionView: UICollectionView?

    open func invalidateLayout() { collectionView?.invalidateMeasuredItems() }

    open func layoutAttributesForSupplementaryView(ofKind elementKind: String,
                                                    at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        collectionView?.layoutAttributesForSupplementaryElement(ofKind: elementKind, at: indexPath)
    }
}

open class UICollectionViewFlowLayout: UICollectionViewLayout {
    public enum ScrollDirection: Int, Sendable { case vertical, horizontal }

    nonisolated public static let automaticSize = CGSize(width: -1, height: -1)
    open var itemSize = CGSize(width: 50, height: 50) { didSet { invalidateLayout() } }
    open var estimatedItemSize: CGSize = .zero { didSet { invalidateLayout() } }
    open var minimumLineSpacing: CGFloat = 10 { didSet { invalidateLayout() } }
    open var minimumInteritemSpacing: CGFloat = 10 { didSet { invalidateLayout() } }
    open var headerReferenceSize: CGSize = .zero { didSet { invalidateLayout() } }
    open var footerReferenceSize: CGSize = .zero { didSet { invalidateLayout() } }
    open var sectionHeadersPinToVisibleBounds = false { didSet { invalidateLayout() } }
    open var sectionFootersPinToVisibleBounds = false { didSet { invalidateLayout() } }
    open var sectionInset: UIEdgeInsets = .zero { didSet { invalidateLayout() } }
    open var scrollDirection: ScrollDirection = .vertical { didSet { invalidateLayout() } }
}

open class UICollectionReusableView: UIView {
    public fileprivate(set) var reuseIdentifier: String?

    public required override init(frame: CGRect) { super.init(frame: frame) }
    public required convenience init() { self.init(frame: .zero) }

    open func prepareForReuse() {}

    open func preferredLayoutAttributesFitting(_ layoutAttributes: UICollectionViewLayoutAttributes)
        -> UICollectionViewLayoutAttributes {
        let estimated = layoutAttributes.estimatedDimensions
        guard !estimated.isEmpty else { return layoutAttributes }
        let widthIsEstimated = estimated.contains(.width)
        let heightIsEstimated = estimated.contains(.height)
        let size = layoutAttributes.size
        let target = CGSize(width: widthIsEstimated ? 0 : size.width, height: heightIsEstimated ? 0 : size.height)
        let constrained = systemLayoutSizeFitting(
            target, withHorizontalFittingPriority: widthIsEstimated ? .fittingSizeLevel : .required,
            verticalFittingPriority: heightIsEstimated ? .fittingSizeLevel : .required
        )
        let proposal = CGSize(width: widthIsEstimated ? .infinity : size.width,
                              height: heightIsEstimated ? .infinity : size.height)
        let fitted = sizeThatFits(proposal)
        if widthIsEstimated { layoutAttributes.size.width = constrained.width > 0 ? constrained.width : fitted.width }
        if heightIsEstimated { layoutAttributes.size.height = constrained.height > 0 ? constrained.height : fitted.height }
        return layoutAttributes
    }
}

open class UICollectionViewCell: UICollectionReusableView, PreviewSelectableCell {
    public let contentView = UIView()
    open var isSelected = false { didSet { updateContentConfiguration() } }
    open var isHighlighted = false { didSet { updateContentConfiguration() } }
    open var contentConfiguration: (any UIContentConfiguration)? {
        didSet { updateContentConfiguration() }
    }
    private let configuredContent = ConfiguredCellContent()
    fileprivate var displayedIndexPath: IndexPath?
    fileprivate var previewListRow: CollectionListRow?
    var owningCollection: UICollectionView? {
        (superview as? UICollectionView) ?? (superview as? OrthogonalCollectionScrollView)?.collection
    }

    public required init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(contentView)
    }

    open override func sizeThatFits(_ size: CGSize) -> CGSize {
        let width = contentWidth(for: size.width)
        if let height = configuredContent.fittedHeight(width: width) {
            return CGSize(width: size.width, height: height)
        }
        let fitted = contentView.systemLayoutSizeFitting(
            CGSize(width: width, height: 0), withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel)
        guard fitted.height > 0 else { return super.sizeThatFits(size) }
        let reservedWidth = size.width == width ? 0 : size.width - width
        return CGSize(width: fitted.width + reservedWidth, height: fitted.height)
    }

    func contentWidth(for width: CGFloat) -> CGFloat { width }

    open override func preferredLayoutAttributesFitting(_ layoutAttributes: UICollectionViewLayoutAttributes)
        -> UICollectionViewLayoutAttributes {
        let fitsWidth = layoutAttributes.estimatedDimensions.contains(.width)
        var width = layoutAttributes.size.width
        if fitsWidth, contentConfiguration == nil {
            let compressed = contentView.systemLayoutSizeFitting(.zero)
            if compressed.width.isFinite, compressed.width > 0 {
                width = compressed.width
            }
        }
        let size = sizeThatFits(CGSize(width: width, height: .infinity))
        if fitsWidth, size.width.isFinite, size.width > 0 { layoutAttributes.size.width = size.width }
        if size.height.isFinite, size.height > 0 { layoutAttributes.size.height = size.height }
        return layoutAttributes
    }

    open override func layoutSubviews() {
        super.layoutSubviews()
        contentView.frame = CGRect(origin: bounds.origin,
                                   size: CGSize(width: contentWidth(for: bounds.width), height: bounds.height))
        if contentConfiguration == nil, let collection = owningCollection,
           let path = displayedIndexPath, collection.measuredItemHeights[path] != nil {
            var contentLayout = AutoLayout()
            try? contentLayout.apply(to: contentView)
        }
        updateContentConfiguration(force: false)
        configuredContent.layout(in: contentView)
    }

    open override func prepareForReuse() {
        super.prepareForReuse()
        isSelected = false
        isHighlighted = false
        configuredContent.reset()
    }

    private func updateContentConfiguration(force: Bool = true) {
        var state = UICellConfigurationState(traitCollection: .current)
        state.isSelected = isSelected
        state.isHighlighted = isHighlighted
        configuredContent.update(contentConfiguration, in: contentView, state: state, force: force)
    }

    func previewTap() -> (label: String, action: @MainActor () -> Void)? {
        guard let collection = owningCollection, collection.allowsSelection,
              let indexPath = displayedIndexPath else { return nil }
        return (previewItemLabel(at: indexPath), { [weak self, weak collection] in
            guard let self else { return }
            collection?.selectPreviewCell(self, at: indexPath)
        })
    }

    func previewItemLabel(at indexPath: IndexPath) -> String {
        accessibilityLabel ?? configuredContent.previewText ?? "Section \(indexPath.section + 1), item \(indexPath.item + 1)"
    }
}

open class UICollectionView: UIScrollView {
    nonisolated public static let elementKindSectionHeader = "UICollectionElementKindSectionHeader"
    nonisolated public static let elementKindSectionFooter = "UICollectionElementKindSectionFooter"

    public struct SupplementaryRegistration<Supplementary: UICollectionReusableView> {
        public typealias Handler = (Supplementary, String, IndexPath) -> Void
        public let elementKind: String
        fileprivate let identifier = UUID().uuidString
        fileprivate let handler: Handler

        public init(elementKind: String, handler: @escaping Handler) {
            self.elementKind = elementKind
            self.handler = handler
        }
    }

    public struct CellRegistration<Cell: UICollectionViewCell, Item> {
        public typealias Handler = (Cell, IndexPath, Item) -> Void
        fileprivate let identifier = UUID().uuidString
        fileprivate let handler: Handler

        public init(handler: @escaping Handler) { self.handler = handler }
    }

    public struct ScrollPosition: OptionSet, Sendable {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let top = Self(rawValue: 1 << 0)
        public static let centeredVertically = Self(rawValue: 1 << 1)
        public static let bottom = Self(rawValue: 1 << 2)
        public static let left = Self(rawValue: 1 << 3)
        public static let centeredHorizontally = Self(rawValue: 1 << 4)
        public static let right = Self(rawValue: 1 << 5)
    }

    open weak var dataSource: (any UICollectionViewDataSource)? { didSet { reloadData() } }
    open override var delegate: (any UIScrollViewDelegate)? {
        didSet { if oldValue !== delegate { setNeedsLayout() } }
    }
    open var allowsSelection = true
    open var isEditing = false {
        didSet {
            if oldValue != isEditing {
                cancelInteractiveMovement()
                invalidatePreviewSwipes()
                setNeedsLayout()
            }
        }
    }
    open var collectionViewLayout: UICollectionViewLayout {
        get { layout }
        set { setCollectionViewLayout(newValue, animated: false) }
    }
    open var numberOfSections: Int { sections.count }
    open var indexPathsForVisibleItems: [IndexPath] { displayed.keys.sorted() }
    open var visibleCells: [UICollectionViewCell] { indexPathsForVisibleItems.compactMap { displayed[$0] } }
    open var indexPathsForSelectedItems: [IndexPath]? { selected.map { [$0] } }

    private var layout: UICollectionViewLayout
    private var displayed: [IndexPath: UICollectionViewCell] = [:]
    private var reconfiguringItem: IndexPath?
    private var reusable: [UICollectionViewCell] = []
    private var registered: [String: UICollectionViewCell.Type] = [:]
    private var supplementaryClasses: [String: [String: UICollectionReusableView.Type]] = [:]
    private var reusableSupplementary: [String: [UICollectionReusableView]] = [:]
    private var displayedSupplementary: [CollectionSupplementaryKey: UICollectionReusableView] = [:]
    private var displayedItemSupplementary: Set<CollectionSupplementaryKey> = []
    private var orthogonalViews: [Int: OrthogonalCollectionScrollView] = [:]
    private let listBackgrounds = ListSectionBackgrounds()
    private let previewRowSwipes = ListRowSwipes()
    private var movement: ListMovement?
    private let reorderScroll = ListReorderScroll()
    var declinedPreviewMove = false
    private var counts: [Int]?
    private var selected: IndexPath?
    private var reloadRevision: UInt = 0
    var previewListRevision: UInt { reloadRevision }
    private lazy var listDragDrop = ListDragDrop()
    open weak var dragDelegate: (any UICollectionViewDragDelegate)? { didSet { updateListDragDrop() } }
    open weak var dropDelegate: (any UICollectionViewDropDelegate)? { didSet { updateListDragDrop() } }
    open var dragInteractionEnabled = true { didSet { updateListDragDrop() } }
    open var hasActiveDrag: Bool { listDragDrop.hasActiveDrag }
    open var hasActiveDrop: Bool { listDragDrop.hasActiveDrop }

    private func updateListDragDrop() {
        listDragDrop.update(self, dragEnabled: dragInteractionEnabled && dragDelegate != nil, dropEnabled: dropDelegate != nil)
    }
    private var batch = ListBatch()
    let listMotion = ListUpdateMotion()
    fileprivate var measuredItemHeights: [IndexPath: CGFloat] = [:]
    private var measuredItemWidths: [IndexPath: CGFloat] = [:]
    private var measuredSupplementarySizes: [CollectionSupplementaryKey: CGSize] = [:]
    private var measuredViewport: CGSize?

    func invalidateMeasuredItems() {
        measuredItemHeights.removeAll()
        measuredItemWidths.removeAll()
        measuredSupplementarySizes.removeAll()
        measuredViewport = nil
        setNeedsLayout()
    }

    override var remeasuresPreviewContent: Bool {
        geometry?.remeasuresContents == true
    }

    private var sections: [Int] {
        if let counts { return counts }
        let revision = reloadRevision
        let items = querySections()
        if revision == reloadRevision { counts = items }
        return items
    }

    private func querySections() -> [Int] {
        guard let dataSource else { return [] }
        let count = max(0, dataSource.numberOfSections(in: self))
        return (0..<count).map { max(0, dataSource.collectionView(self, numberOfItemsInSection: $0)) }
    }

    public init(frame: CGRect, collectionViewLayout layout: UICollectionViewLayout) {
        self.layout = layout
        super.init(frame: frame)
        layout.collectionView = self
        backgroundColor = defaultBackgroundColor
    }

    public override convenience init(frame: CGRect) {
        self.init(frame: frame, collectionViewLayout: UICollectionViewFlowLayout())
    }

    public required convenience init() { self.init(frame: .zero) }

    open func setCollectionViewLayout(_ newLayout: UICollectionViewLayout, animated: Bool) {
        guard layout !== newLayout, newLayout.collectionView == nil else { return }
        cancelInteractiveMovement()
        invalidatePreviewSwipes()
        let usesDefaultBackground = backgroundColor === defaultBackgroundColor
        layout.collectionView = nil
        layout = newLayout
        if usesDefaultBackground { backgroundColor = defaultBackgroundColor }
        removeOrthogonalViews()
        invalidateMeasuredItems()
        newLayout.collectionView = self
        setNeedsLayout()
    }

    private var defaultBackgroundColor: UIColor {
        (layout as? UICollectionViewCompositionalLayout)?.listBackgroundColor ?? .systemBackground
    }

    open func numberOfItems(inSection section: Int) -> Int {
        let sections = self.sections
        return sections.indices.contains(section) ? sections[section] : 0
    }

    open func register(_ cellClass: AnyClass?, forCellWithReuseIdentifier identifier: String) {
        let type = cellClass as? UICollectionViewCell.Type
        precondition(cellClass == nil || type != nil, "Register a UICollectionViewCell subclass.")
        registered[identifier] = type
        reusable.removeAll { $0.reuseIdentifier == identifier }
    }

    open func dequeueReusableCell(withReuseIdentifier identifier: String, for indexPath: IndexPath) -> UICollectionViewCell {
        guard let type = registered[identifier] else {
            preconditionFailure("Register a UICollectionViewCell for \(identifier) before dequeuing it.")
        }
        if reconfiguringItem == indexPath, let cell = displayed[indexPath],
           cell.reuseIdentifier == identifier, Swift.type(of: cell) == type {
            return cell
        }
        if let index = reusable.lastIndex(where: { $0.reuseIdentifier == identifier && Swift.type(of: $0) == type }) {
            let cell = reusable.remove(at: index)
            cell.prepareForReuse()
            return cell
        }
        let cell = type.init(frame: .zero)
        cell.reuseIdentifier = identifier
        return cell
    }

    public func dequeueConfiguredReusableCell<Cell: UICollectionViewCell, Item>(
        using registration: CellRegistration<Cell, Item>, for indexPath: IndexPath, item: Item?
    ) -> Cell {
        if registered[registration.identifier] == nil {
            register(Cell.self, forCellWithReuseIdentifier: registration.identifier)
        }
        guard let cell = dequeueReusableCell(withReuseIdentifier: registration.identifier, for: indexPath) as? Cell else {
            preconditionFailure("A cell registration must dequeue its own cell class.")
        }
        if let item { registration.handler(cell, indexPath, item) }
        return cell
    }

    open func register(_ viewClass: AnyClass?, forSupplementaryViewOfKind elementKind: String,
                       withReuseIdentifier identifier: String) {
        let type = viewClass as? UICollectionReusableView.Type
        precondition(viewClass == nil || type != nil, "Register a UICollectionReusableView subclass.")
        supplementaryClasses[elementKind, default: [:]][identifier] = type
        reusableSupplementary[elementKind]?.removeAll { $0.reuseIdentifier == identifier }
    }

    open func dequeueReusableSupplementaryView(ofKind elementKind: String, withReuseIdentifier identifier: String,
                                                for indexPath: IndexPath) -> UICollectionReusableView {
        guard let type = supplementaryClasses[elementKind]?[identifier] else {
            preconditionFailure("Register a supplementary view for \(elementKind) and \(identifier) before dequeuing it.")
        }
        if let index = reusableSupplementary[elementKind]?.lastIndex(where: {
            $0.reuseIdentifier == identifier && Swift.type(of: $0) == type
        }), let view = reusableSupplementary[elementKind]?.remove(at: index) {
            view.prepareForReuse()
            return view
        }
        let view = type.init(frame: .zero)
        view.reuseIdentifier = identifier
        return view
    }

    public func dequeueConfiguredReusableSupplementary<Supplementary: UICollectionReusableView>(
        using registration: SupplementaryRegistration<Supplementary>, for indexPath: IndexPath
    ) -> Supplementary {
        let kind = registration.elementKind
        if supplementaryClasses[kind]?[registration.identifier] == nil {
            register(Supplementary.self, forSupplementaryViewOfKind: kind, withReuseIdentifier: registration.identifier)
        }
        guard let view = dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: registration.identifier,
                                                          for: indexPath) as? Supplementary else {
            preconditionFailure("A supplementary registration must dequeue its own view class.")
        }
        registration.handler(view, kind, indexPath)
        return view
    }

    open func supplementaryView(forElementKind elementKind: String, at indexPath: IndexPath) -> UICollectionReusableView? {
        displayedSupplementary[CollectionSupplementaryKey(kind: elementKind, path: indexPath)]
    }

    open func indexPathsForVisibleSupplementaryElements(ofKind elementKind: String) -> [IndexPath] {
        displayedSupplementary.keys.filter { $0.kind == elementKind }.map(\.path).sorted()
    }

    open func visibleSupplementaryViews(ofKind elementKind: String) -> [UICollectionReusableView] {
        indexPathsForVisibleSupplementaryElements(ofKind: elementKind).compactMap {
            supplementaryView(forElementKind: elementKind, at: $0)
        }
    }

    open func layoutAttributesForSupplementaryElement(ofKind elementKind: String,
                                                      at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        let key = CollectionSupplementaryKey(kind: elementKind, path: indexPath)
        guard let geometry else { return nil }
        if let boundary = geometry.supplementary.first(where: { $0.key == key }) {
            return boundary.attributes(for: boundary.frame(in: bounds, axis: geometry.axis))
        }
        guard let item = geometry.itemSupplementaryLayout(for: key) else { return nil }
        let offset = indexPath.count == 2 ? orthogonalViews[indexPath.section]?.contentOffset ?? .zero : .zero
        return item.attributes(for: item.naturalFrame.offsetBy(dx: -offset.x, dy: -offset.y))
    }

    open func cellForItem(at indexPath: IndexPath) -> UICollectionViewCell? { displayed[indexPath] }

    open func indexPath(for cell: UICollectionViewCell) -> IndexPath? {
        guard let path = cell.displayedIndexPath, displayed[path] === cell else { return nil }
        return path
    }

    open func indexPathForItem(at point: CGPoint) -> IndexPath? {
        guard let geometry, bounds.contains(point) else { return nil }
        let sample = CGSize(width: 1, height: 1)
        for (section, host) in orthogonalViews where host.superview === self && host.frame.contains(point) {
            let local = CGPoint(x: point.x - host.frame.minX + host.bounds.minX,
                                y: point.y - host.frame.minY + host.bounds.minY)
            return geometry.orthogonalItems(in: CGRect(origin: local, size: sample), section: section)
                .first { $0.frame.contains(local) }?.path
        }
        return geometry.visibleItems(in: CGRect(origin: point, size: sample)).first { $0.frame.contains(point) }?.path
    }

    open func beginInteractiveMovementForItem(at indexPath: IndexPath) -> Bool {
        let revision = reloadRevision
        guard movement == nil, batch.depth == 0, let cell = displayed[indexPath], let host = cell.superview as? UIScrollView,
              host === self || host.superview === self && (host as? OrthogonalCollectionScrollView)?.collection === self,
              dataSource?.collectionView(self, canMoveItemAt: indexPath) == true, reloadRevision == revision,
              displayed[indexPath] === cell else { return false }
        movement = ListMovement(source: indexPath, target: indexPath,
                                position: CGPoint(x: cell.frame.midX, y: cell.frame.midY))
        cell.previewIsMoving = true
        (host as? OrthogonalCollectionScrollView)?.isReordering = true
        previewRowSwipes.close()
        setNeedsLayout()
        return true
    }

    open func updateInteractiveMovementTargetPosition(_ targetPosition: CGPoint) {
        guard let move = movement, let host = movementHost(for: move.source) else { return }
        if host === self {
            trackPreviewMove(at: targetPosition, in: host)
        } else {
            let point = CGPoint(x: targetPosition.x - host.frame.minX + host.bounds.minX,
                                y: targetPosition.y - host.frame.minY + host.bounds.minY)
            trackPreviewMove(at: point, in: host)
        }
    }

    private func movementHost(for path: IndexPath) -> UIScrollView? {
        guard let host = displayed[path]?.superview as? UIScrollView,
              host === self || host.superview === self else { return nil }
        return host
    }

    private func trackPreviewMove(at point: CGPoint, in host: UIScrollView) {
        guard let movement, point.x.isFinite, point.y.isFinite, let geometry else { return }
        let source = movement.source
        let axis = host === self ? geometry.axis : geometry.orthogonalSection(at: source.section)?.axis ?? geometry.axis
        continuePreviewMove(at: point, in: host)
        guard self.movement?.source == source else { return }
        reorderScroll.track(point, in: host, axis: axis) { [weak self, weak host] point in
            guard let host else { return }
            self?.continuePreviewMove(at: point, in: host)
        }
    }

    private func continuePreviewMove(at point: CGPoint, in host: UIScrollView) {
        guard let move = movement, let geometry else { return }
        let viewport = host === self ? bounds : host.bounds.intersection(bounds.offsetBy(
            dx: host.bounds.minX - host.frame.minX, dy: host.bounds.minY - host.frame.minY))
        let proposed: IndexPath?
        let crossesHosts = host === self && orthogonalViews.values.contains { $0.superview === self && $0.frame.contains(point) }
        if viewport.contains(point), !crossesHosts {
            let items = host === self ? geometry.visibleItems(in: viewport)
                : geometry.orthogonalItems(in: viewport, section: move.source.section)
            func distance(_ frame: CGRect) -> CGFloat { hypot(frame.midX - point.x, frame.midY - point.y) }
            proposed = items.first { $0.frame.contains(point) }?.path
                ?? items.min { distance($0.frame) < distance($1.frame) }?.path
        } else {
            proposed = nil
        }
        updatePreviewMove(position: point, proposed: proposed)
    }

    open func cancelInteractiveMovement() {
        reorderScroll.stop()
        guard let move = movement else { return }
        (movementHost(for: move.source) as? OrthogonalCollectionScrollView)?.isReordering = false
        movement = nil
        displayed[move.source]?.previewIsMoving = false
        setNeedsLayout()
    }

    open func endInteractiveMovement() {
        guard let move = movement else { return }
        cancelInteractiveMovement()
        guard let target = move.target, target != move.source, let dataSource else { return }
        let before = sections
        let revision = reloadRevision
        declinedPreviewMove = false
        dataSource.collectionView(self, moveItemAt: move.source, to: target)
        guard reloadRevision == revision, !declinedPreviewMove else { return }
        let after = querySections()
        guard reloadRevision == revision else { return }
        guard let mapping = move.mapping(before: before, after: after, revision: revision) else { reloadData(); return }
        _ = applyListUpdate(mapping, counts: after, animated: true)
    }

    private func updatePreviewMove(position: CGPoint, proposed: IndexPath?) {
        guard var move = movement else { return }
        let revision = reloadRevision
        let target = proposed.map { path in
            (delegate as? any UICollectionViewDelegate)?.collectionView(self,
                targetIndexPathForMoveOfItemFromOriginalIndexPath: move.source, atCurrentIndexPath: move.target ?? move.source,
                toProposedIndexPath: path) ?? path
        }
        guard reloadRevision == revision, movement?.source == move.source else { return }
        let isOrthogonal = movementHost(for: move.source) is OrthogonalCollectionScrollView
        move.target = target.flatMap {
            guard move.accepts($0, counts: sections) else { return nil }
            return (isOrthogonal ? $0.section == move.source.section
                : geometry?.orthogonalSection(at: $0.section) == nil) ? $0 : nil
        }
        move.position = position
        movement = move
        setNeedsLayout()
    }

    func handlePreviewMove(_ cell: UICollectionViewListCell, phase: GestureEvent.Phase, point: CGPoint) {
        if phase == .cancelled {
            cancelInteractiveMovement()
            return
        }
        guard let path = indexPath(for: cell) else { return }
        if movement == nil, phase == .changed { _ = beginInteractiveMovementForItem(at: path) }
        guard movement?.source == path, let host = movementHost(for: path) else { return }
        trackPreviewMove(at: point, in: host)
        if phase == .ended { endInteractiveMovement() }
    }

    func stepPreviewMove(_ cell: UICollectionViewListCell, by step: Int) {
        guard let path = indexPath(for: cell) else { return }
        let target = IndexPath(item: path.item + step, section: path.section)
        guard let geometry, let host = movementHost(for: path), let frame = movementFrame(for: target, in: host, geometry: geometry),
              beginInteractiveMovementForItem(at: path) else { return }
        updatePreviewMove(position: CGPoint(x: frame.midX, y: frame.midY), proposed: target)
        endInteractiveMovement()
    }

    private func movementFrame(for path: IndexPath, in host: UIScrollView, geometry: any CollectionLayoutGeometry) -> CGRect? {
        guard let frame = geometry.frame(for: path) else { return nil }
        return host === self ? frame : frame.offsetBy(dx: -host.frame.minX, dy: -host.frame.minY)
    }

    func previewSwipeRows() -> [ObjectIdentifier: ListSwipeRow] {
        guard !isEditing, movement == nil else { return [:] }
        let revision = reloadRevision
        let layout = self.layout
        return previewRowSwipes.rows(in: self, cells: visibleCells, indexPath: { cell in
            guard !self.isEditing, self.reloadRevision == revision, self.layout === layout,
                  cell.previewListRow != nil else { return nil }
            return self.indexPath(for: cell)
        }) { cell, path, edge in
            guard let configuration = cell.previewListRow?.configuration else { return nil }
            let provider = edge == .leading ? configuration.leadingSwipeActionsConfigurationProvider
                : configuration.trailingSwipeActionsConfigurationProvider
            return provider?(path)
        }
    }

    private func invalidatePreviewSwipes() {
        previewRowSwipes.close()
        for cell in displayed.values { cell.previewSwipeIDs = nil }
    }

    open func reloadData() {
        cancelInteractiveMovement()
        _ = listMotion.start(animated: false)
        reloadRevision &+= 1
        counts = nil
        invalidateMeasuredItems()
        selected = nil
        for indexPath in Array(displayed.keys) { recycleCell(at: indexPath) }
        for key in Array(displayedSupplementary.keys) { recycleSupplementary(at: key) }
        removeOrthogonalViews()
        setNeedsLayout()
    }

    open func performBatchUpdates(_ updates: (() -> Void)?, completion: ((Bool) -> Void)? = nil) {
        performBatchUpdates({ updates?() }, completion: completion)
    }

    // Swift cannot spell an optional nonescaping closure like the SDK's imported block.
    open func performBatchUpdates(_ updates: () -> Void, completion: ((Bool) -> Void)? = nil) {
        startUpdates()
        updates()
        finishUpdates(completion: completion)
    }

    open func insertSections(_ sections: IndexSet) { updateSections(.insert(Array(sections))) }
    open func deleteSections(_ sections: IndexSet) { updateSections(.delete(Array(sections))) }
    open func reloadSections(_ sections: IndexSet) { updateSections(.reload(Array(sections))) }

    open func moveSection(_ section: Int, toSection newSection: Int) {
        updateSections(.move(section, newSection))
    }

    open func insertItems(at indexPaths: [IndexPath]) { updateItems(.insert(indexPaths)) }
    open func deleteItems(at indexPaths: [IndexPath]) { updateItems(.delete(indexPaths)) }
    open func reloadItems(at indexPaths: [IndexPath]) { updateItems(.reload(indexPaths)) }

    open func reconfigureItems(at indexPaths: [IndexPath]) {
        updateItems(.reconfigure(indexPaths))
    }

    open func moveItem(at indexPath: IndexPath, to newIndexPath: IndexPath) {
        updateItems(.move(indexPath, newIndexPath))
    }

    private func startUpdates() {
        let counts = sections
        batch.begin(counts: counts, revision: reloadRevision)
    }

    private func updateSections(_ operation: ListChanges<Int>.Operation) {
        startUpdates()
        batch.changeSections(operation, animated: true)
        finishUpdates(completion: nil)
    }

    private func updateItems(_ operation: ListChanges<IndexPath>.Operation) {
        startUpdates()
        batch.changeItems(operation, animated: true)
        finishUpdates(completion: nil)
    }

    private func finishUpdates(completion: ((Bool) -> Void)?) {
        guard let updates = batch.end(completion: completion) else { return }
        let counts = querySections()
        guard updates.revision == reloadRevision, let mapping = updates.mapping(to: counts) else {
            reloadData()
            layoutIfNeeded()
            listMotion.complete(updates.completions, finished: false, animated: false)
            return
        }
        if updates.isEmpty {
            setNeedsLayout()
            layoutIfNeeded()
            listMotion.complete(updates.completions, finished: true, animated: false)
        } else {
            let revision = reloadRevision &+ 1
            let animated = applyListUpdate(mapping, counts: counts, animated: updates.animated)
            listMotion.complete(updates.completions, finished: reloadRevision == revision, animated: animated)
        }
    }

    func applyListUpdate(_ mapping: ListUpdateMapping, counts: [Int], animated: Bool) -> Bool {
        cancelInteractiveMovement()
        reloadRevision &+= 1
        let revision = reloadRevision
        invalidatePreviewSwipes()
        self.counts = counts
        selected = selected.flatMap(mapping.item)
        for path in Array(displayed.keys) where mapping.retainedItem(path) == nil { recycleCell(at: path) }
        displayed = remapListEntries(displayed, by: mapping.retainedItem)
        for (path, cell) in displayed {
            cell.displayedIndexPath = path
            (cell as? UICollectionViewListCell)?.resetPreviewReorderHandle()
        }
        measuredItemHeights = remapListEntries(measuredItemHeights, by: mapping.retainedItem)
        measuredItemWidths = remapListEntries(measuredItemWidths, by: mapping.retainedItem)

        for (section, view) in orthogonalViews where mapping.retainedSection(section) == nil {
            view.removeFromSuperview()
        }
        orthogonalViews = remapListEntries(orthogonalViews, by: mapping.retainedSection)

        let global = (layout as? UICollectionViewCompositionalLayout)?.configuration.boundarySupplementaryItems ?? []
        let globalKinds = Set(global.map(\.elementKind))
        let itemKeys = displayedItemSupplementary
        let supplementaryPath: (CollectionSupplementaryKey) -> CollectionSupplementaryKey? = { key in
            if key.path.section == 0 && globalKinds.contains(key.kind) { return key }
            let path = itemKeys.contains(key) ? mapping.retainedItem(key.path) :
                mapping.retainedSection(key.path.section).map { IndexPath(item: key.path.item, section: $0) }
            guard let path, path.section != 0 || !globalKinds.contains(key.kind) else { return nil }
            return .init(kind: key.kind, path: path)
        }
        for key in Array(displayedSupplementary.keys) where supplementaryPath(key) == nil {
            recycleSupplementary(at: key)
            guard revision == reloadRevision else { return false }
        }
        // Recompute offscreen measurements when their views are requested.
        measuredSupplementarySizes = remapListEntries(
            measuredSupplementarySizes.filter { displayedSupplementary[$0.key] != nil }, by: supplementaryPath)
        displayedSupplementary = remapListEntries(displayedSupplementary, by: supplementaryPath)
        displayedItemSupplementary = Set(itemKeys.compactMap(supplementaryPath))
        for path in mapping.reconfiguredDestinations {
            reconfigureVisibleItem(at: path, revision: revision)
            guard revision == reloadRevision else { return false }
        }
        let animates = listMotion.start(animated: animated)
        setNeedsLayout()
        layoutIfNeeded()
        return animates && reloadRevision == revision
    }

    private func reconfigureVisibleItem(at path: IndexPath, revision: UInt) {
        guard let cell = displayed[path], let dataSource else {
            measuredItemHeights[path] = nil
            measuredItemWidths[path] = nil
            return
        }
        let previous = reconfiguringItem
        reconfiguringItem = path
        defer { reconfiguringItem = previous }
        let updated = dataSource.collectionView(self, cellForItemAt: path)
        guard revision == reloadRevision else { return }
        precondition(updated === cell, "Return the existing collection cell when reconfiguring an item.")
        cell.setNeedsLayout()
    }

    open func scrollToItem(at indexPath: IndexPath, at scrollPosition: ScrollPosition, animated: Bool) {
        guard let geometry, let frame = geometry.frame(for: indexPath) else { return }
        if let section = geometry.orthogonalSection(at: indexPath.section) {
            let view = orthogonalView(at: indexPath.section, section: section)
            let item = frame.offsetBy(dx: -section.frame.minX, dy: -section.frame.minY)
            let target = scrollTarget(for: item, at: scrollPosition, in: view.bounds, axis: section.axis)
            view.setContentOffset(section.offset(at: target), animated: animated && view.superview != nil)
            let outer = scrollTarget(for: section.frame, at: scrollPosition, in: bounds, axis: geometry.axis)
            setContentOffset(geometry.offset(at: outer, viewport: bounds.size), animated: animated)
            setNeedsLayout()
        } else {
            let target = scrollTarget(for: frame, at: scrollPosition, in: bounds, axis: geometry.axis)
            setContentOffset(geometry.offset(at: target, viewport: bounds.size), animated: animated)
        }
    }

    private func scrollTarget(for frame: CGRect, at position: ScrollPosition, in viewport: CGRect,
                              axis: UICollectionViewFlowLayout.ScrollDirection) -> CGFloat {
        let leading: ScrollPosition = axis == .vertical ? .top : .left
        let center: ScrollPosition = axis == .vertical ? .centeredVertically : .centeredHorizontally
        let trailing: ScrollPosition = axis == .vertical ? .bottom : .right
        let offset = axis.primary(viewport.origin)
        let start = axis.primary(frame.origin)
        let length = axis.primary(frame.size)
        let available = axis.primary(viewport.size)
        if position.contains(leading) { return start }
        if position.contains(center) { return start + (length - available) / 2 }
        if position.contains(trailing) { return start + length - available }
        if start < offset { return start }
        if start + length > offset + available { return start + length - available }
        return offset
    }

    open func selectItem(at indexPath: IndexPath?, animated: Bool, scrollPosition: ScrollPosition) {
        if let indexPath, geometry?.frame(for: indexPath) == nil { return }
        if let selected { displayed[selected]?.isSelected = false }
        selected = indexPath
        if let indexPath {
            displayed[indexPath]?.isSelected = true
            if !scrollPosition.isEmpty { scrollToItem(at: indexPath, at: scrollPosition, animated: animated) }
        }
    }

    open func deselectItem(at indexPath: IndexPath, animated: Bool) {
        guard selected == indexPath else { return }
        selectItem(at: nil, animated: animated, scrollPosition: [])
    }

    fileprivate func selectPreviewCell(_ cell: UICollectionViewCell, at indexPath: IndexPath) {
        guard allowsSelection, movement == nil, displayed[indexPath] === cell else { return }
        let revision = reloadRevision
        let delegate = delegate as? any UICollectionViewDelegate
        guard delegate?.collectionView(self, shouldSelectItemAt: indexPath) != false,
              revision == reloadRevision, displayed[indexPath] === cell else { return }
        selectItem(at: indexPath, animated: false, scrollPosition: [])
        delegate?.collectionView(self, didSelectItemAt: indexPath)
    }

    override var updatesPreviewOnScroll: Bool { true }

    open override func layoutSubviews() {
        super.layoutSubviews()
        guard batch.depth == 0 else { return }
        let revision = reloadRevision
        if measuredViewport != bounds.size {
            measuredItemHeights.removeAll()
            measuredItemWidths.removeAll()
            measuredSupplementarySizes.removeAll()
            measuredViewport = bounds.size
        }
        guard var geometry else {
            contentSize = bounds.size
            listBackgrounds.display([:], in: self)
            for indexPath in Array(displayed.keys) { recycleCell(at: indexPath) }
            for key in Array(displayedSupplementary.keys) { recycleSupplementary(at: key) }
            removeOrthogonalViews()
            return
        }
        guard reloadRevision == revision else { return }
        var measured: Set<IndexPath> = []
        var measuredSupplementary: Set<CollectionSupplementaryKey> = []
        let viewportOrigin = geometry.axis.primary(contentOffset)
        let initialExtent = geometry.axis.primary(geometry.contentSize) - geometry.axis.primary(bounds.size)
        let followsEnd = geometry.remeasuresContents && viewportOrigin > 0 && viewportOrigin >= initialExtent
        let anchor = viewportOrigin > 0 && geometry.remeasuresContents ? geometry.visibleItems(in: bounds).first : nil
        for _ in 0..<8 {
            contentSize = geometry.contentSize
            let correction = anchor.flatMap { item in
                geometry.frame(for: item.path).map { geometry.axis.primary($0.origin) - geometry.axis.primary(item.frame.origin) }
            } ?? 0
            let adjusted = followsEnd ? geometry.axis.primary(geometry.contentSize) : viewportOrigin + correction
            let offset = geometry.offset(at: adjusted, viewport: bounds.size)
            if offset != contentOffset { contentOffset = offset }
            guard reloadRevision == revision else { return }
            let hosts = mountOrthogonalViews(using: geometry)
            var visible = geometry.visibleItems(in: bounds).map { ($0.path, $0.frame, self as UIView) }
            for (section, host) in hosts {
                visible += geometry.orthogonalItems(in: host.bounds, section: section).map { ($0.path, $0.frame, host) }
            }
            let paths = Set(visible.map { $0.0 })
            for path in Array(displayed.keys) where !paths.contains(path) && movement?.source != path { recycleCell(at: path) }
            listBackgrounds.display(geometry.listSectionBackgrounds.filter { $0.value.frame.intersects(bounds) }, in: self)
            var resized = false
            var orderedCells: [ObjectIdentifier: [UIView]] = [:]
            for (path, frame, host) in visible {
                let cell: UICollectionViewCell
                if let existing = displayed[path] {
                    cell = existing
                } else if let dataSource {
                    cell = dataSource.collectionView(self, cellForItemAt: path)
                    guard reloadRevision == revision else { return }
                    precondition(cell.superview == nil, "Provide a separate UICollectionViewCell for each visible item.")
                    cell.displayedIndexPath = path
                    cell.previewListTransitionID = Preview.allocateViewID()
                    cell.isSelected = selected == path
                    displayed[path] = cell
                } else {
                    continue
                }
                cell.frame = frame
                if cell.superview !== host { host.addSubview(cell) }
                let listRow = geometry.listRow(at: path)
                cell.previewListRow = listRow
                if let listCell = cell as? UICollectionViewListCell {
                    listCell.applyListRow(listRow, editing: isEditing)
                    let canReorder = listCell.wantsPreviewReorderHandle &&
                        dataSource?.collectionView(self, canMoveItemAt: path) == true
                    guard reloadRevision == revision else { return }
                    listCell.showPreviewReorderHandle(at: path, enabled: canReorder, itemCount: sections[path.section])
                }
                if let movement, movement.source != path, let scroll = host as? UIScrollView {
                    let slot = movement.slot(for: path)
                    if slot != path, let targetFrame = movementFrame(for: slot, in: scroll, geometry: geometry) {
                        cell.frame.origin = CGPoint(x: targetFrame.midX - frame.width / 2, y: targetFrame.midY - frame.height / 2)
                    }
                }
                orderedCells[ObjectIdentifier(host), default: []].append(cell)
                if geometry.estimatesHeight(at: path), measured.insert(path).inserted {
                    let attributes = UICollectionViewLayoutAttributes(forCellWith: path)
                    attributes.frame = frame
                    let estimatesWidth = geometry.estimatesWidth(at: path)
                    attributes.estimatedDimensions = estimatesWidth ? [.width, .height] : .height
                    let size = cell.preferredLayoutAttributesFitting(attributes).size
                    guard reloadRevision == revision else { return }
                    if let height = fittedLength(size.height) {
                        let rounded = max(listRow == nil ? 1 : CollectionListRow.minimumHeight, height)
                        resized = resized || (measuredItemHeights[path] ?? frame.height) != rounded
                        measuredItemHeights[path] = rounded
                    }
                    if estimatesWidth, let width = fittedLength(size.width) {
                        resized = resized || (measuredItemWidths[path] ?? frame.width) != width
                        measuredItemWidths[path] = width
                    }
                }
            }
            for cells in orderedCells.values { cells.first?.superview?.orderListCells(cells) }
            let resizedSupplementary = displaySupplementary(using: geometry, hosts: hosts, revision: revision,
                                                              measured: &measuredSupplementary)
            guard reloadRevision == revision else { return }
            if let movement, let cell = displayed[movement.source], let host = movementHost(for: movement.source),
               var frame = movementFrame(for: movement.source, in: host, geometry: geometry) {
                frame.origin = CGPoint(x: movement.position.x - frame.width / 2, y: movement.position.y - frame.height / 2)
                cell.frame = frame
                host.bringSubviewToFront(cell)
            }
            if reusable.count > visible.count { reusable.removeFirst(reusable.count - visible.count) }
            guard resized || resizedSupplementary, let updated = self.geometry else { return }
            geometry = updated
        }
        setNeedsLayout()
    }

    private var geometry: (any CollectionLayoutGeometry)? {
        if let compositional = layout as? UICollectionViewCompositionalLayout {
            return compositional.geometry(counts: sections, viewport: bounds.size,
                                          heights: measuredViewport == bounds.size ? measuredItemHeights : [:],
                                          supplementarySizes: measuredViewport == bounds.size ? measuredSupplementarySizes : [:])
        }
        guard let flow = layout as? UICollectionViewFlowLayout else { return nil }
        return CollectionGeometry(flow: flow, counts: sections, viewport: bounds.size,
                                  widths: measuredViewport == bounds.size ? measuredItemWidths : [:],
                                  heights: measuredViewport == bounds.size ? measuredItemHeights : [:],
                                  collection: self, delegate: delegate as? any UICollectionViewDelegateFlowLayout)
    }

    private func orthogonalView(at index: Int, section: OrthogonalCollectionSection) -> OrthogonalCollectionScrollView {
        let view = orthogonalViews[index] ?? OrthogonalCollectionScrollView(frame: section.frame)
        view.collection = self
        view.apply(section, scrollEnabled: isScrollEnabled)
        orthogonalViews[index] = view
        return view
    }

    private func mountOrthogonalViews(using geometry: any CollectionLayoutGeometry) -> [(Int, OrthogonalCollectionScrollView)] {
        let visible = geometry.visibleOrthogonalSections(in: bounds)
        let indices = Set(visible)
        for (index, view) in orthogonalViews where !indices.contains(index) {
            if movement?.source.section == index, view.isReordering { cancelInteractiveMovement() }
            view.removeFromSuperview()
            if geometry.orthogonalSection(at: index) == nil { orthogonalViews[index] = nil }
        }
        return visible.compactMap { index in
            guard let section = geometry.orthogonalSection(at: index) else { return nil }
            let view = orthogonalView(at: index, section: section)
            if view.superview !== self { addSubview(view) }
            return (index, view)
        }
    }

    private func removeOrthogonalViews() {
        for view in orthogonalViews.values { view.removeFromSuperview() }
        orthogonalViews.removeAll()
    }

    private func displaySupplementary(using geometry: any CollectionLayoutGeometry,
                                      hosts: [(Int, OrthogonalCollectionScrollView)], revision: UInt,
                                      measured: inout Set<CollectionSupplementaryKey>) -> Bool {
        var elements = geometry.visibleSupplementary(in: bounds).map { ($0.item, $0.frame, self as UIView) }
        for (index, host) in hosts {
            guard let section = geometry.orthogonalSection(at: index) else { continue }
            let items = geometry.orthogonalSupplementary(in: host.bounds, section: index)
            elements += CollectionSupplementaryLayout.elements(items, in: host.bounds, axis: section.axis).map { ($0.item, $0.frame, host) }
        }
        let paths = Set(elements.map { $0.0.key })
        for key in Array(displayedSupplementary.keys) where !paths.contains(key) {
            recycleSupplementary(at: key)
            guard reloadRevision == revision else { return false }
        }

        let delegate = self.delegate as? any UICollectionViewDelegate
        var ordering: [ObjectIdentifier: SupplementaryOrdering] = [:]
        var visited: Set<CollectionSupplementaryKey> = []
        var resized = false
        for (item, frame, host) in elements {
            let key = item.key
            guard visited.insert(key).inserted else { continue }
            let view: UICollectionReusableView
            if let existing = displayedSupplementary[key] {
                view = existing
                view.frame = frame
                if view.superview !== host { host.addSubview(view) }
            } else if let dataSource {
                view = dataSource.collectionView(self, viewForSupplementaryElementOfKind: key.kind, at: key.path)
                guard reloadRevision == revision else { return false }
                precondition(view.superview == nil, "Provide a separate view for each visible supplementary element.")
                view.frame = frame
                displayedSupplementary[key] = view
                host.addSubview(view)
                delegate?.collectionView(self, willDisplaySupplementaryView: view, forElementKind: key.kind, at: key.path)
                guard reloadRevision == revision else { return false }
            } else {
                continue
            }
            if geometry.itemSupplementaryLayout(for: key) != nil {
                displayedItemSupplementary.insert(key)
            } else {
                displayedItemSupplementary.remove(key)
            }
            if !item.estimatedDimensions.isEmpty, measured.insert(key).inserted {
                let fitting = view.preferredLayoutAttributesFitting(item.attributes(for: frame))
                guard reloadRevision == revision else { return false }
                let previous = measuredSupplementarySizes[key] ?? .zero
                let width = item.estimatedDimensions.contains(.width) ? fittedLength(fitting.size.width) ?? previous.width : 0
                let height = item.estimatedDimensions.contains(.height) ? fittedLength(fitting.size.height) ?? previous.height : 0
                let size = CGSize(width: width, height: height)
                if size != previous {
                    measuredSupplementarySizes[key] = size
                    resized = resized || (width > 0 && width != frame.width) || (height > 0 && height != frame.height)
                }
            }
            let identity = ObjectIdentifier(host)
            if item.zIndex < 0 {
                ordering[identity, default: SupplementaryOrdering(host: host)].behind.append(view)
            } else {
                ordering[identity, default: SupplementaryOrdering(host: host)].inFront.append(view)
            }
        }

        for order in ordering.values { order.apply() }

        let visibleCounts = Dictionary(grouping: paths, by: \.kind).mapValues(\.count)
        for kind in Array(reusableSupplementary.keys) {
            guard let count = reusableSupplementary[kind]?.count else { continue }
            let limit = max(supplementaryClasses[kind]?.count ?? 0, visibleCounts[kind] ?? 0)
            if count > limit { reusableSupplementary[kind]?.removeFirst(count - limit) }
        }
        return resized
    }

    private struct SupplementaryOrdering {
        let host: UIView
        var behind: [UICollectionReusableView] = []
        var inFront: [UICollectionReusableView] = []

        @MainActor
        func apply() {
            if !zip(host.subviews.prefix(behind.count), behind).allSatisfy({ $0.0 === $0.1 }) {
                for view in behind.reversed() { host.sendSubviewToBack(view) }
            }
            if !zip(host.subviews.suffix(inFront.count), inFront).allSatisfy({ $0.0 === $0.1 }) {
                for view in inFront { host.bringSubviewToFront(view) }
            }
        }
    }

    private func fittedLength(_ value: CGFloat) -> CGFloat? {
        value.isFinite && value > 0 ? ceil(value) : nil
    }

    private func recycleSupplementary(at key: CollectionSupplementaryKey) {
        displayedItemSupplementary.remove(key)
        guard let view = displayedSupplementary.removeValue(forKey: key) else { return }
        view.previewContentID = nil
        view.removeFromSuperview()
        if let identifier = view.reuseIdentifier, supplementaryClasses[key.kind]?[identifier] == Swift.type(of: view) {
            reusableSupplementary[key.kind, default: []].append(view)
        }
        let delegate = delegate as? any UICollectionViewDelegate
        delegate?.collectionView(self, didEndDisplayingSupplementaryView: view, forElementOfKind: key.kind, at: key.path)
    }

    private func recycleCell(at path: IndexPath) {
        guard let cell = displayed.removeValue(forKey: path) else { return }
        previewRowSwipes.close(for: cell)
        (cell as? UICollectionViewListCell)?.resetPreviewReorderHandle()
        cell.displayedIndexPath = nil
        cell.previewListRow = nil
        cell.resetPreviewListIdentity()
        cell.removeFromSuperview()
        if let identifier = cell.reuseIdentifier, registered[identifier] == Swift.type(of: cell) { reusable.append(cell) }
    }
}

protocol CollectionLayoutGeometry {
    var axis: UICollectionViewFlowLayout.ScrollDirection { get }
    var contentSize: CGSize { get }
    var supplementary: [CollectionSupplementaryLayout] { get }
    var hasEstimatedHeights: Bool { get }
    var listSectionBackgrounds: [Int: ListSectionBackground] { get }
    func listRow(at path: IndexPath) -> CollectionListRow?
    func estimatesHeight(at path: IndexPath) -> Bool
    func estimatesWidth(at path: IndexPath) -> Bool
    func frame(for path: IndexPath) -> CGRect?
    func visibleItems(in bounds: CGRect) -> [(path: IndexPath, frame: CGRect)]
    func itemSupplementaryLayout(for key: CollectionSupplementaryKey) -> CollectionSupplementaryLayout?
    func itemSupplementary(in bounds: CGRect) -> [CollectionSupplementaryLayout]
    func orthogonalSection(at index: Int) -> OrthogonalCollectionSection?
    func visibleOrthogonalSections(in bounds: CGRect) -> [Int]
    func orthogonalItems(in bounds: CGRect, section index: Int) -> [CollectionItemFrame]
    func orthogonalSupplementary(in bounds: CGRect, section: Int) -> [CollectionSupplementaryLayout]
}

extension CollectionLayoutGeometry {
    var supplementary: [CollectionSupplementaryLayout] { [] }
    var listSectionBackgrounds: [Int: ListSectionBackground] { [:] }
    func listRow(at path: IndexPath) -> CollectionListRow? { nil }
    var remeasuresContents: Bool { hasEstimatedHeights || supplementary.contains { !$0.estimatedDimensions.isEmpty } }

    func itemSupplementaryLayout(for key: CollectionSupplementaryKey) -> CollectionSupplementaryLayout? { nil }
    func itemSupplementary(in bounds: CGRect) -> [CollectionSupplementaryLayout] { [] }
    func orthogonalSection(at index: Int) -> OrthogonalCollectionSection? { nil }
    func visibleOrthogonalSections(in bounds: CGRect) -> [Int] { [] }
    func orthogonalItems(in bounds: CGRect, section index: Int) -> [CollectionItemFrame] { [] }
    func orthogonalSupplementary(in bounds: CGRect, section: Int) -> [CollectionSupplementaryLayout] { [] }

    func visibleSupplementary(in bounds: CGRect) -> [(item: CollectionSupplementaryLayout, frame: CGRect)] {
        CollectionSupplementaryLayout.elements(supplementary + itemSupplementary(in: bounds), in: bounds, axis: axis)
    }

    var hasEstimatedHeights: Bool { false }
    func estimatesHeight(at path: IndexPath) -> Bool { false }
    func estimatesWidth(at path: IndexPath) -> Bool { false }

    func offset(at value: CGFloat, viewport: CGSize) -> CGPoint {
        let maximum = max(0, axis.primary(contentSize) - axis.primary(viewport))
        return axis.point(primary: min(max(0, value), maximum), cross: 0)
    }
}

extension UICollectionViewFlowLayout.ScrollDirection {
    var perpendicular: Self { self == .vertical ? .horizontal : .vertical }
    func primary(_ size: CGSize) -> CGFloat { self == .vertical ? size.height : size.width }
    func primary(_ point: CGPoint) -> CGFloat { self == .vertical ? point.y : point.x }
    func cross(_ size: CGSize) -> CGFloat { self == .vertical ? size.width : size.height }
    func cross(_ point: CGPoint) -> CGFloat { self == .vertical ? point.x : point.y }
    func point(primary: CGFloat, cross: CGFloat) -> CGPoint {
        self == .vertical ? CGPoint(x: cross, y: primary) : CGPoint(x: primary, y: cross)
    }
    func size(primary: CGFloat, cross: CGFloat) -> CGSize {
        self == .vertical ? CGSize(width: cross, height: primary) : CGSize(width: primary, height: cross)
    }
}

@MainActor
public protocol UICollectionViewDelegateFlowLayout: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                        referenceSizeForHeaderInSection section: Int) -> CGSize
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                        referenceSizeForFooterInSection section: Int) -> CGSize
}

extension UICollectionViewDelegateFlowLayout {
    public func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                               referenceSizeForHeaderInSection section: Int) -> CGSize {
        (collectionViewLayout as? UICollectionViewFlowLayout)?.headerReferenceSize ?? .zero
    }

    public func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                               referenceSizeForFooterInSection section: Int) -> CGSize {
        (collectionViewLayout as? UICollectionViewFlowLayout)?.footerReferenceSize ?? .zero
    }
}

private struct CollectionGeometry: CollectionLayoutGeometry {
    private struct Section {
        let count: Int
        let start: CGFloat
        let lines: Int
        let fitted: FittedLines?
    }

    private struct FittedLines {
        struct Line {
            let start: CGFloat
            let end: CGFloat
            let items: Range<Int>
        }

        let frames: [CGRect]
        let lines: [Line]
        let end: CGFloat

        init(count: Int, section: Int, start: CGFloat, crossInset: CGFloat, available: CGFloat,
             estimate: CGSize, widths: [IndexPath: CGFloat], heights: [IndexPath: CGFloat],
             axis: UICollectionViewFlowLayout.ScrollDirection, spacing: CGFloat, lineSpacing: CGFloat) {
            var frames: [CGRect] = []
            var lines: [Line] = []
            var line: [CGSize] = []
            var length: CGFloat = 0
            var used: CGFloat = 0
            var primary = start
            var end = start

            func finishLine() {
                let first = frames.count
                let gap = line.count > 1 ? max(spacing, (available - used) / CGFloat(line.count - 1)) : spacing
                var cross = crossInset
                for size in line {
                    let centered = primary + (length - axis.primary(size)) / 2
                    frames.append(CGRect(origin: axis.point(primary: centered, cross: cross), size: size))
                    cross += axis.cross(size) + gap
                }
                end = primary + length
                lines.append(Line(start: primary, end: end, items: first..<frames.count))
                primary = end + lineSpacing
                line.removeAll(keepingCapacity: true)
                length = 0
                used = 0
            }

            for item in 0..<count {
                let path = IndexPath(item: item, section: section)
                let fitted = CGSize(width: widths[path] ?? estimate.width, height: heights[path] ?? estimate.height)
                let cross = min(axis.cross(fitted), max(1, available))
                if !line.isEmpty, used + CGFloat(line.count) * spacing + cross > available { finishLine() }
                used += cross
                let primaryLength = axis.primary(fitted)
                length = max(length, primaryLength)
                line.append(axis.size(primary: primaryLength, cross: cross))
            }
            if !line.isEmpty { finishLine() }
            self.frames = frames
            self.lines = lines
            self.end = end
        }

        func visibleItems(from start: CGFloat, to end: CGFloat) -> Range<Int> {
            var low = 0
            var high = lines.count
            while low < high {
                let middle = low + (high - low) / 2
                if lines[middle].end > start {
                    high = middle
                } else {
                    low = middle + 1
                }
            }
            let stop = lines[low...].firstIndex { $0.start >= end } ?? lines.count
            guard low < stop else { return 0..<0 }
            return lines[low].items.lowerBound..<lines[stop - 1].items.upperBound
        }
    }

    let axis: UICollectionViewFlowLayout.ScrollDirection
    let contentSize: CGSize
    private let itemSize: CGSize
    private let itemsPerLine: Int
    private let lineStride: CGFloat
    private let itemStride: CGFloat
    private let crossInset: CGFloat
    private let sections: [Section]
    let supplementary: [CollectionSupplementaryLayout]
    let hasEstimatedHeights: Bool

    @MainActor
    init?(flow: UICollectionViewFlowLayout, counts: [Int], viewport: CGSize,
          widths: [IndexPath: CGFloat], heights: [IndexPath: CGFloat],
          collection: UICollectionView, delegate: (any UICollectionViewDelegateFlowLayout)?) {
        let axis = flow.scrollDirection
        let estimate = flow.estimatedItemSize
        let estimates = estimate != .zero
        let initialSize = estimates && estimate != UICollectionViewFlowLayout.automaticSize ? estimate : flow.itemSize
        let length = axis.primary(initialSize)
        let initialWidth = axis.cross(initialSize)
        guard length.isFinite, initialWidth.isFinite, length > 0, initialWidth > 0 else { return nil }
        let insets = flow.sectionInset
        func nonnegative(_ value: CGFloat) -> CGFloat { value.isFinite ? max(0, value) : 0 }

        let start = nonnegative(axis == .vertical ? insets.top : insets.left)
        let end = nonnegative(axis == .vertical ? insets.bottom : insets.right)
        let crossInset = nonnegative(axis == .vertical ? insets.left : insets.top)
        let crossEnd = nonnegative(axis == .vertical ? insets.right : insets.bottom)
        let spacing = nonnegative(flow.minimumInteritemSpacing)
        let lineSpacing = nonnegative(flow.minimumLineSpacing)
        let available = max(0, axis.cross(viewport) - crossInset - crossEnd)
        let width = estimates ? min(initialWidth, max(1, available)) : initialWidth
        let itemSize = axis.size(primary: length, cross: width)
        let slots = ((available + spacing) / (width + spacing)).rounded(.down)
        let itemsPerLine = max(1, Int(exactly: slots) ?? 1)
        let gap = itemsPerLine > 1 ? max(spacing, (available - CGFloat(itemsPerLine) * width) / CGFloat(itemsPerLine - 1)) : spacing
        var sections: [Section] = []
        var supplementary: [CollectionSupplementaryLayout] = []
        var cursor: CGFloat = 0
        let fittedSections = Set(widths.keys.map(\.section)).union(heights.keys.map(\.section))
        for (index, count) in counts.enumerated() {
            let headerSize = delegate?.collectionView(collection, layout: flow, referenceSizeForHeaderInSection: index)
                ?? flow.headerReferenceSize
            let footerSize = delegate?.collectionView(collection, layout: flow, referenceSizeForFooterInSection: index)
                ?? flow.footerReferenceSize
            let header = nonnegative(axis.primary(headerSize))
            let footer = nonnegative(axis.primary(footerSize))
            let lines = count / itemsPerLine + (count % itemsPerLine == 0 ? 0 : 1)
            let headerEnd = cursor + header
            let firstItem = headerEnd + start
            let fitted = estimates && count > 0 && fittedSections.contains(index) ? FittedLines(
                count: count, section: index, start: firstItem, crossInset: crossInset, available: available,
                estimate: itemSize, widths: widths, heights: heights, axis: axis, spacing: spacing,
                lineSpacing: lineSpacing) : nil
            sections.append(Section(count: count, start: firstItem, lines: lines, fitted: fitted))
            let footerStart = lines > 0
                ? (fitted?.end ?? (firstItem + CGFloat(lines) * length + CGFloat(lines - 1) * lineSpacing)) + end
                : headerEnd
            let path = IndexPath(item: 0, section: index)
            let cross = axis.cross(viewport)
            if header > 0 {
                let key = CollectionSupplementaryKey(kind: UICollectionView.elementKindSectionHeader, path: path)
                let frame = CGRect(origin: axis.point(primary: cursor, cross: 0), size: axis.size(primary: header, cross: cross))
                supplementary.append(.init(key: key, naturalFrame: frame, zIndex: 0,
                                           pin: flow.sectionHeadersPinToVisibleBounds ? .leading(limit: footerStart - header) : nil))
            }
            if footer > 0 {
                let key = CollectionSupplementaryKey(kind: UICollectionView.elementKindSectionFooter, path: path)
                let frame = CGRect(origin: axis.point(primary: footerStart, cross: 0), size: axis.size(primary: footer, cross: cross))
                supplementary.append(.init(key: key, naturalFrame: frame, zIndex: 0,
                                           pin: flow.sectionFootersPinToVisibleBounds ? .trailing(limit: headerEnd) : nil))
            }
            cursor = footerStart + footer
        }
        guard cursor.isFinite, length + lineSpacing < .infinity, width + gap < .infinity else { return nil }
        self.axis = axis
        self.contentSize = axis.size(primary: cursor, cross: axis.cross(viewport))
        self.itemSize = itemSize
        self.itemsPerLine = itemsPerLine
        self.lineStride = length + lineSpacing
        self.itemStride = width + gap
        self.crossInset = crossInset
        self.sections = sections
        self.supplementary = supplementary
        self.hasEstimatedHeights = estimates
    }

    func estimatesHeight(at path: IndexPath) -> Bool { hasEstimatedHeights }
    func estimatesWidth(at path: IndexPath) -> Bool { hasEstimatedHeights }

    func frame(for path: IndexPath) -> CGRect? {
        guard path.count == 2, sections.indices.contains(path.section) else { return nil }
        let section = sections[path.section]
        guard (0..<section.count).contains(path.item) else { return nil }
        return frame(section: section, item: path.item)
    }

    private func frame(section: Section, item: Int) -> CGRect {
        if let fitted = section.fitted { return fitted.frames[item] }
        let primary = section.start + CGFloat(item / itemsPerLine) * lineStride
        let cross = crossInset + CGFloat(item % itemsPerLine) * itemStride
        return CGRect(origin: axis.point(primary: primary, cross: cross), size: itemSize)
    }

    func visibleItems(in bounds: CGRect) -> [(path: IndexPath, frame: CGRect)] {
        guard !bounds.isEmpty else { return [] }
        let start = axis.primary(bounds.origin)
        let end = start + axis.primary(bounds.size)
        var result: [(IndexPath, CGRect)] = []
        for (index, section) in sections.enumerated() where section.lines > 0 {
            guard section.start < end else { break }
            if let fitted = section.fitted {
                for item in fitted.visibleItems(from: start, to: end) {
                    let rect = fitted.frames[item]
                    if rect.intersects(bounds) {
                        result.append((IndexPath(item: item, section: index), rect))
                    }
                }
                continue
            }
            let first = Int(exactly: max(0, ((start - section.start) / lineStride).rounded(.down))) ?? section.lines
            let last = min(section.lines, Int(exactly: ((end - section.start) / lineStride).rounded(.up)) ?? section.lines)
            guard first < last else { continue }
            for line in first..<last {
                let firstItem = line * itemsPerLine
                let lineCount = min(itemsPerLine, section.count - firstItem)
                for item in firstItem..<(firstItem + lineCount) {
                    let rect = frame(section: section, item: item)
                    if rect.intersects(bounds) { result.append((IndexPath(item: item, section: index), rect)) }
                }
            }
        }
        return result
    }
}
#endif
