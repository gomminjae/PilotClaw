#if os(WASI)
import Foundation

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
}

extension UICollectionViewDataSource {
    public func numberOfSections(in collectionView: UICollectionView) -> Int { 1 }
}

@MainActor
public protocol UICollectionViewDelegate: UIScrollViewDelegate {
    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath)
}

extension UICollectionViewDelegate {
    public func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool { true }
    public func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {}
}

@MainActor
open class UICollectionViewLayoutAttributes: NSObject {
    public let indexPath: IndexPath
    open var frame = CGRect.zero
    open var size: CGSize {
        get { frame.size }
        set { frame.size = newValue }
    }

    public init(forCellWith indexPath: IndexPath) { self.indexPath = indexPath }
}

@MainActor
open class UICollectionViewLayout: NSObject {
    public fileprivate(set) weak var collectionView: UICollectionView?

    open func invalidateLayout() { collectionView?.invalidateMeasuredItems() }
}

open class UICollectionViewFlowLayout: UICollectionViewLayout {
    public enum ScrollDirection: Int { case vertical, horizontal }

    open var itemSize = CGSize(width: 50, height: 50) { didSet { invalidateLayout() } }
    open var minimumLineSpacing: CGFloat = 10 { didSet { invalidateLayout() } }
    open var minimumInteritemSpacing: CGFloat = 10 { didSet { invalidateLayout() } }
    open var sectionInset: UIEdgeInsets = .zero { didSet { invalidateLayout() } }
    open var scrollDirection: ScrollDirection = .vertical { didSet { invalidateLayout() } }
}

open class UICollectionReusableView: UIView {
    public fileprivate(set) var reuseIdentifier: String?

    public required override init(frame: CGRect) { super.init(frame: frame) }
    public required convenience init() { self.init(frame: .zero) }

    open func prepareForReuse() {}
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

    public required init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(contentView)
    }

    open override func sizeThatFits(_ size: CGSize) -> CGSize {
        if let height = configuredContent.fittedHeight(width: size.width) {
            return CGSize(width: size.width, height: height)
        }
        let fitted = contentView.systemLayoutSizeFitting(
            CGSize(width: size.width, height: 0), withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel)
        return fitted.height > 0 ? fitted : super.sizeThatFits(size)
    }

    open func preferredLayoutAttributesFitting(_ layoutAttributes: UICollectionViewLayoutAttributes)
        -> UICollectionViewLayoutAttributes {
        let size = sizeThatFits(CGSize(width: layoutAttributes.size.width, height: .infinity))
        if size.height.isFinite, size.height > 0 { layoutAttributes.size.height = size.height }
        return layoutAttributes
    }

    open override func layoutSubviews() {
        super.layoutSubviews()
        contentView.frame = bounds
        if contentConfiguration == nil, let collection = superview as? UICollectionView,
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
        guard let collection = superview as? UICollectionView, collection.allowsSelection,
              let indexPath = displayedIndexPath else { return nil }
        let label = accessibilityLabel ?? configuredContent.previewText ?? "Section \(indexPath.section + 1), item \(indexPath.item + 1)"
        return (label, { [weak self, weak collection] in
            guard let self else { return }
            collection?.selectPreviewCell(self, at: indexPath)
        })
    }
}

open class UICollectionViewListCell: UICollectionViewCell {
    open func defaultContentConfiguration() -> UIListContentConfiguration { .cell() }
}

open class UICollectionView: UIScrollView {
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
    open var allowsSelection = true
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
    private var reusable: [UICollectionViewCell] = []
    private var registered: [String: UICollectionViewCell.Type] = [:]
    private var counts: [Int]?
    private var selected: IndexPath?
    private var reloadRevision: UInt = 0
    fileprivate var measuredItemHeights: [IndexPath: CGFloat] = [:]
    private var measuredViewport: CGSize?

    func invalidateMeasuredItems() {
        measuredItemHeights.removeAll()
        measuredViewport = nil
        setNeedsLayout()
    }

    override var remeasuresPreviewContent: Bool {
        geometry?.hasEstimatedHeights == true
    }

    private var sections: [Int] {
        guard let dataSource else { return [] }
        if let counts { return counts }
        let revision = reloadRevision
        let count = max(0, dataSource.numberOfSections(in: self))
        let items = (0..<count).map { max(0, dataSource.collectionView(self, numberOfItemsInSection: $0)) }
        if revision == reloadRevision { counts = items }
        return items
    }

    public init(frame: CGRect, collectionViewLayout layout: UICollectionViewLayout) {
        self.layout = layout
        super.init(frame: frame)
        layout.collectionView = self
        backgroundColor = .systemBackground
    }

    public override convenience init(frame: CGRect) {
        self.init(frame: frame, collectionViewLayout: UICollectionViewFlowLayout())
    }

    public required convenience init() { self.init(frame: .zero) }

    open func setCollectionViewLayout(_ newLayout: UICollectionViewLayout, animated: Bool) {
        guard layout !== newLayout, newLayout.collectionView == nil else { return }
        layout.collectionView = nil
        layout = newLayout
        invalidateMeasuredItems()
        newLayout.collectionView = self
        setNeedsLayout()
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

    open func cellForItem(at indexPath: IndexPath) -> UICollectionViewCell? { displayed[indexPath] }

    open func indexPath(for cell: UICollectionViewCell) -> IndexPath? {
        cell.superview === self ? cell.displayedIndexPath : nil
    }

    open func reloadData() {
        reloadRevision &+= 1
        counts = nil
        invalidateMeasuredItems()
        selected = nil
        for indexPath in Array(displayed.keys) { recycleCell(at: indexPath) }
        setNeedsLayout()
    }

    open func scrollToItem(at indexPath: IndexPath, at scrollPosition: ScrollPosition, animated: Bool) {
        guard let geometry, let frame = geometry.frame(for: indexPath) else { return }
        let axis = geometry.axis
        let leading: ScrollPosition = axis == .vertical ? .top : .left
        let center: ScrollPosition = axis == .vertical ? .centeredVertically : .centeredHorizontally
        let trailing: ScrollPosition = axis == .vertical ? .bottom : .right
        let offset = axis.primary(bounds.origin)
        let start = axis.primary(frame.origin)
        let length = axis.primary(frame.size)
        let viewport = axis.primary(bounds.size)
        let next: CGFloat
        if scrollPosition.contains(leading) { next = start }
        else if scrollPosition.contains(center) { next = start + (length - viewport) / 2 }
        else if scrollPosition.contains(trailing) { next = start + length - viewport }
        else if start < offset { next = start }
        else if start + length > offset + viewport { next = start + length - viewport }
        else { return }
        setContentOffset(geometry.offset(at: next, viewport: bounds.size), animated: animated)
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
        guard allowsSelection, displayed[indexPath] === cell else { return }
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
        let revision = reloadRevision
        if measuredViewport != bounds.size {
            measuredItemHeights.removeAll()
            measuredViewport = bounds.size
        }
        guard var geometry else {
            contentSize = bounds.size
            for indexPath in Array(displayed.keys) { recycleCell(at: indexPath) }
            return
        }
        guard reloadRevision == revision else { return }
        var measured: Set<IndexPath> = []
        let viewportOrigin = geometry.axis.primary(contentOffset)
        let anchor = geometry.hasEstimatedHeights ? geometry.visibleItems(in: bounds).first : nil
        for _ in 0..<8 {
            contentSize = geometry.contentSize
            let correction = anchor.flatMap { item in
                geometry.frame(for: item.path).map { geometry.axis.primary($0.origin) - geometry.axis.primary(item.frame.origin) }
            } ?? 0
            let offset = geometry.offset(at: viewportOrigin + correction, viewport: bounds.size)
            if offset != contentOffset { contentOffset = offset }
            guard reloadRevision == revision else { return }
            let visible = geometry.visibleItems(in: bounds)
            let paths = Set(visible.map(\.path))
            for path in Array(displayed.keys) where !paths.contains(path) { recycleCell(at: path) }
            var resized = false
            for (path, frame) in visible {
                let cell: UICollectionViewCell
                if let existing = displayed[path] {
                    cell = existing
                } else if let dataSource {
                    cell = dataSource.collectionView(self, cellForItemAt: path)
                    guard reloadRevision == revision else { return }
                    precondition(cell.superview == nil, "Provide a separate UICollectionViewCell for each visible item.")
                    cell.displayedIndexPath = path
                    cell.isSelected = selected == path
                    displayed[path] = cell
                    addSubview(cell)
                } else {
                    continue
                }
                cell.frame = frame
                if geometry.estimatesHeight(at: path), measured.insert(path).inserted {
                    let attributes = UICollectionViewLayoutAttributes(forCellWith: path)
                    attributes.frame = frame
                    let height = cell.preferredLayoutAttributesFitting(attributes).size.height
                    guard reloadRevision == revision else { return }
                    if height.isFinite, height > 0 {
                        let rounded = max(1, ceil(height))
                        resized = resized || rounded != frame.height
                        measuredItemHeights[path] = rounded
                    }
                }
            }
            if reusable.count > visible.count { reusable.removeFirst(reusable.count - visible.count) }
            guard resized, let updated = self.geometry else { return }
            geometry = updated
        }
        setNeedsLayout()
    }

    private var geometry: (any CollectionLayoutGeometry)? {
        if let compositional = layout as? UICollectionViewCompositionalLayout {
            return compositional.geometry(counts: sections, viewport: bounds.size,
                                          heights: measuredViewport == bounds.size ? measuredItemHeights : [:])
        }
        guard let flow = layout as? UICollectionViewFlowLayout else { return nil }
        return CollectionGeometry(flow: flow, counts: sections, viewport: bounds.size)
    }

    private func recycleCell(at path: IndexPath) {
        guard let cell = displayed.removeValue(forKey: path) else { return }
        cell.displayedIndexPath = nil
        cell.previewContentID = nil
        cell.removeFromSuperview()
        if let identifier = cell.reuseIdentifier, registered[identifier] == Swift.type(of: cell) { reusable.append(cell) }
    }
}

protocol CollectionLayoutGeometry {
    var axis: UICollectionViewFlowLayout.ScrollDirection { get }
    var contentSize: CGSize { get }
    var hasEstimatedHeights: Bool { get }
    func estimatesHeight(at path: IndexPath) -> Bool
    func frame(for path: IndexPath) -> CGRect?
    func visibleItems(in bounds: CGRect) -> [(path: IndexPath, frame: CGRect)]
}

extension CollectionLayoutGeometry {
    var hasEstimatedHeights: Bool { false }
    func estimatesHeight(at path: IndexPath) -> Bool { false }

    func offset(at value: CGFloat, viewport: CGSize) -> CGPoint {
        let maximum = max(0, axis.primary(contentSize) - axis.primary(viewport))
        return axis.point(primary: min(max(0, value), maximum), cross: 0)
    }
}

extension UICollectionViewFlowLayout.ScrollDirection {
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

private struct CollectionGeometry: CollectionLayoutGeometry {
    private struct Section {
        let count: Int
        let start: CGFloat
        let lines: Int
    }

    let axis: UICollectionViewFlowLayout.ScrollDirection
    let contentSize: CGSize
    private let itemSize: CGSize
    private let itemsPerLine: Int
    private let lineStride: CGFloat
    private let itemStride: CGFloat
    private let crossInset: CGFloat
    private let sections: [Section]

    @MainActor
    init?(flow: UICollectionViewFlowLayout, counts: [Int], viewport: CGSize) {
        let axis = flow.scrollDirection
        let itemSize = flow.itemSize
        let length = axis.primary(itemSize)
        let width = axis.cross(itemSize)
        guard length.isFinite, width.isFinite, length > 0, width > 0 else { return nil }
        let insets = flow.sectionInset
        func nonnegative(_ value: CGFloat) -> CGFloat { value.isFinite ? max(0, value) : 0 }

        let start = nonnegative(axis == .vertical ? insets.top : insets.left)
        let end = nonnegative(axis == .vertical ? insets.bottom : insets.right)
        let crossInset = nonnegative(axis == .vertical ? insets.left : insets.top)
        let crossEnd = nonnegative(axis == .vertical ? insets.right : insets.bottom)
        let spacing = nonnegative(flow.minimumInteritemSpacing)
        let lineSpacing = nonnegative(flow.minimumLineSpacing)
        let available = max(0, axis.cross(viewport) - crossInset - crossEnd)
        let slots = ((available + spacing) / (width + spacing)).rounded(.down)
        let itemsPerLine = max(1, Int(exactly: slots) ?? 1)
        let gap = itemsPerLine > 1 ? max(spacing, (available - CGFloat(itemsPerLine) * width) / CGFloat(itemsPerLine - 1)) : spacing
        let sectionsAndEnd = counts.reduce(into: (sections: [Section](), cursor: CGFloat(0))) { result, count in
            let lines = count / itemsPerLine + (count % itemsPerLine == 0 ? 0 : 1)
            result.sections.append(Section(count: count, start: result.cursor + start, lines: lines))
            if lines > 0 { result.cursor += start + CGFloat(lines) * length + CGFloat(lines - 1) * lineSpacing + end }
        }
        guard sectionsAndEnd.cursor.isFinite, length + lineSpacing < .infinity, width + gap < .infinity else { return nil }
        self.axis = axis
        self.contentSize = axis.size(primary: sectionsAndEnd.cursor, cross: axis.cross(viewport))
        self.itemSize = itemSize
        self.itemsPerLine = itemsPerLine
        self.lineStride = length + lineSpacing
        self.itemStride = width + gap
        self.crossInset = crossInset
        self.sections = sectionsAndEnd.sections
    }

    func frame(for path: IndexPath) -> CGRect? {
        guard path.count == 2, sections.indices.contains(path.section) else { return nil }
        let section = sections[path.section]
        guard (0..<section.count).contains(path.item) else { return nil }
        return frame(section: section, item: path.item)
    }

    private func frame(section: Section, item: Int) -> CGRect {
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
