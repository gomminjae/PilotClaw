#if os(WASI)
import Foundation

extension IndexPath {
    public init(row: Int, section: Int) {
        self.init(indexes: [section, row])
    }

    public var section: Int { self[0] }
    public var row: Int { self[1] }
}

@MainActor
public protocol UITableViewDataSource: AnyObject {
    func numberOfSections(in tableView: UITableView) -> Int
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell
}

extension UITableViewDataSource {
    public func numberOfSections(in tableView: UITableView) -> Int { 1 }
}

@MainActor
public protocol UITableViewDelegate: UIScrollViewDelegate {
    func tableView(_ tableView: UITableView, willSelectRowAt indexPath: IndexPath) -> IndexPath?
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath)
}

extension UITableViewDelegate {
    public func tableView(_ tableView: UITableView, willSelectRowAt indexPath: IndexPath) -> IndexPath? { indexPath }
    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {}
}

open class UITableViewCell: UIView, PreviewSelectableCell {
    public enum CellStyle: Int { case `default`, subtitle = 3 }
    public enum SelectionStyle: Int { case none, `default` = 3 }
    public enum SeparatorStyle: Int { case none, singleLine }

    open private(set) var reuseIdentifier: String?
    public let contentView = UIView()
    open var textLabel: UILabel? { primaryLabel }
    open var detailTextLabel: UILabel? { secondaryLabel }
    open var contentConfiguration: (any UIContentConfiguration)? {
        didSet { updateContentConfiguration() }
    }
    open var isHighlighted = false {
        didSet { updateContentConfiguration() }
    }

    open var selectionStyle: SelectionStyle = .default {
        didSet { updateSelectionAppearance() }
    }
    open var isSelected = false {
        didSet {
            updateSelectionAppearance()
            updateContentConfiguration()
        }
    }

    private let configuredContent = ConfiguredCellContent()
    private let primaryLabel = UILabel()
    private var secondaryLabel: UILabel?
    private let selectionBackground = UIView()
    private let separator = UIView()
    fileprivate var displayedIndexPath: IndexPath?

    public required init(style: CellStyle, reuseIdentifier: String?) {
        self.reuseIdentifier = reuseIdentifier
        super.init(frame: .zero)
        configure(style)
    }

    public required init() {
        super.init()
        configure(.default)
    }

    private func configure(_ style: CellStyle) {
        selectionBackground.backgroundColor = .systemGray4
        selectionBackground.isHidden = true
        addSubview(selectionBackground)
        addSubview(contentView)
        contentView.addSubview(primaryLabel)
        if style == .subtitle {
            let label = UILabel()
            label.font = .systemFont(ofSize: 13)
            contentView.addSubview(label)
            secondaryLabel = label
        }
        addSubview(separator)
    }

    open func setSelected(_ selected: Bool, animated: Bool) {
        isSelected = selected
    }

    open func prepareForReuse() {
        isSelected = false
        isHighlighted = false
        configuredContent.reset()
    }

    open func defaultContentConfiguration() -> UIListContentConfiguration {
        secondaryLabel == nil ? .cell() : .subtitleCell()
    }

    private func updateContentConfiguration(force: Bool = true) {
        primaryLabel.isHidden = contentConfiguration != nil
        secondaryLabel?.isHidden = contentConfiguration != nil
        var state = UICellConfigurationState(traitCollection: .current)
        state.isSelected = isSelected
        state.isHighlighted = isHighlighted
        configuredContent.update(contentConfiguration, in: contentView, state: state, force: force)
    }

    private func updateSelectionAppearance() {
        selectionBackground.isHidden = !isSelected || selectionStyle == .none
    }

    open override func sizeThatFits(_ size: CGSize) -> CGSize {
        let width = size.width
        let height = configuredContent.fittedHeight(width: width) ?? {
            let contentSize = contentView.systemLayoutSizeFitting(
                CGSize(width: width, height: 0), withHorizontalFittingPriority: .required,
                verticalFittingPriority: .fittingSizeLevel)
            if contentSize.height > 0 { return contentSize.height }
            let proposal = CGSize(width: max(0, width - 32), height: .infinity)
            return max(44, primaryLabel.sizeThatFits(proposal).height +
                       (secondaryLabel?.sizeThatFits(proposal).height ?? 0) + 16)
        }()
        return CGSize(width: width, height: height)
    }

    open override func layoutSubviews() {
        super.layoutSubviews()
        contentView.frame = bounds
        updateContentConfiguration(force: false)
        configuredContent.layout(in: contentView)
        selectionBackground.frame = bounds
        let width = max(0, bounds.width - 32)
        let automatic = (superview as? UITableView)?.rowHeight == UITableView.automaticDimension
        if automatic, contentConfiguration == nil {
            var contentLayout = AutoLayout()
            try? contentLayout.apply(to: contentView)
        }
        let proposal = CGSize(width: width, height: .infinity)
        let lineHeight = min(bounds.height, automatic && primaryLabel.numberOfLines != 1
                             ? primaryLabel.sizeThatFits(proposal).height : 24)
        var top = (bounds.height - lineHeight) / 2
        if let secondaryLabel, secondaryLabel.text?.isEmpty == false {
            let detailHeight = min(max(0, bounds.height - lineHeight), automatic && secondaryLabel.numberOfLines != 1
                                   ? secondaryLabel.sizeThatFits(proposal).height : 16)
            top -= detailHeight / 2
            secondaryLabel.frame = CGRect(x: 16, y: top + lineHeight, width: width, height: detailHeight)
        } else {
            secondaryLabel?.frame = .zero
        }
        primaryLabel.frame = CGRect(x: 16, y: top, width: width, height: lineHeight)
        let pixel = 1 / max(1, UIScreen.main.scale)
        separator.frame = CGRect(x: 16, y: max(0, bounds.height - pixel), width: max(0, bounds.width - 16), height: pixel)
    }

    fileprivate func setSeparator(_ color: UIColor?) {
        separator.backgroundColor = color
    }

    var previewSelection: (table: UITableView, indexPath: IndexPath)? {
        guard let table = superview as? UITableView, table.allowsSelection, let displayedIndexPath else { return nil }
        return (table, displayedIndexPath)
    }

    func previewTap() -> (label: String, action: @MainActor () -> Void)? {
        guard let (table, indexPath) = previewSelection else { return nil }
        return (previewRowLabel ?? "Row \(indexPath.row + 1)", { [weak self, weak table] in
            guard let self else { return }
            table?.selectPreviewCell(self, at: indexPath)
        })
    }

    private var previewRowLabel: String? {
        let title = [textLabel?.text, detailTextLabel?.text].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        return accessibilityLabel ?? configuredContent.previewText ?? (title.isEmpty ? nil : title)
    }
}

open class UITableView: UIScrollView {
    public enum Style: Int { case plain }
    public enum ScrollPosition: Int { case none, top, middle, bottom }

    public static let automaticDimension: CGFloat = -1
    public let style: Style
    open weak var dataSource: (any UITableViewDataSource)? {
        didSet { reloadData() }
    }
    open var rowHeight: CGFloat = 44 {
        didSet { if rowHeight != oldValue { invalidateRowHeights() } }
    }
    open var estimatedRowHeight: CGFloat = UITableView.automaticDimension {
        didSet { if estimatedRowHeight != oldValue { invalidateRowHeights() } }
    }
    open var separatorColor: UIColor? = .systemGray4 {
        didSet { setNeedsLayout() }
    }
    open var separatorStyle: UITableViewCell.SeparatorStyle = .singleLine {
        didSet { setNeedsLayout() }
    }
    open var allowsSelection = true
    open private(set) var indexPathForSelectedRow: IndexPath?
    open var numberOfSections: Int { sections.count }
    open var indexPathsForVisibleRows: [IndexPath]? {
        let paths = displayedCells.keys.sorted()
        return paths.isEmpty ? nil : paths
    }
    open var visibleCells: [UITableViewCell] {
        displayedCells.keys.sorted().compactMap { displayedCells[$0] }
    }

    private var registeredCells: [String: UITableViewCell.Type] = [:]
    private var reusableCells: [UITableViewCell] = []
    private var displayedCells: [IndexPath: UITableViewCell] = [:]
    private var sectionRows: [Int]?
    private var reloadRevision: UInt = 0

    private var measuredHeights: [IndexPath: CGFloat] = [:]
    private var measuredWidth: CGFloat?
    private var usesAutomaticHeight: Bool { rowHeight == Self.automaticDimension }
    private var rowExtent: CGFloat {
        let height = usesAutomaticHeight ? estimatedRowHeight : rowHeight
        return height.isFinite && height > 0 ? height : 44
    }

    private func invalidateRowHeights() {
        measuredHeights.removeAll()
        measuredWidth = nil
        setNeedsLayout()
    }

    private var rowGeometry: TableRowGeometry {
        .init(counts: sections, width: bounds.width, estimate: rowExtent,
              heights: measuredWidth == bounds.width ? measuredHeights : [:])
    }

    override var remeasuresPreviewContent: Bool { usesAutomaticHeight }

    private var sections: [Int] {
        if let sectionRows { return sectionRows }
        guard let dataSource else { return [] }
        let revision = reloadRevision
        let count = max(0, dataSource.numberOfSections(in: self))
        let rows = (0..<count).map { max(0, dataSource.tableView(self, numberOfRowsInSection: $0)) }
        if reloadRevision == revision { sectionRows = rows }
        return rows
    }

    public init(frame: CGRect, style: Style) {
        self.style = style
        super.init(frame: frame)
        backgroundColor = .systemBackground
    }

    public override convenience init(frame: CGRect) {
        self.init(frame: frame, style: .plain)
    }

    public required init() {
        style = .plain
        super.init()
        backgroundColor = .systemBackground
    }

    open func numberOfRows(inSection section: Int) -> Int {
        let sections = self.sections
        return sections.indices.contains(section) ? sections[section] : 0
    }

    open func register(_ cellClass: AnyClass?, forCellReuseIdentifier identifier: String) {
        let type = cellClass as? UITableViewCell.Type
        precondition(cellClass == nil || type != nil, "Register a UITableViewCell subclass.")
        registeredCells[identifier] = type
        reusableCells.removeAll { $0.reuseIdentifier == identifier }
    }

    open func dequeueReusableCell(withIdentifier identifier: String) -> UITableViewCell? {
        if let index = reusableCells.lastIndex(where: { $0.reuseIdentifier == identifier }) {
            let cell = reusableCells.remove(at: index)
            cell.prepareForReuse()
            return cell
        }
        return registeredCells[identifier]?.init(style: .default, reuseIdentifier: identifier)
    }

    open func dequeueReusableCell(withIdentifier identifier: String, for indexPath: IndexPath) -> UITableViewCell {
        guard let cell = dequeueReusableCell(withIdentifier: identifier) else {
            preconditionFailure("Register a UITableViewCell for \(identifier) before dequeuing it.")
        }
        return cell
    }

    open func cellForRow(at indexPath: IndexPath) -> UITableViewCell? {
        displayedCells[indexPath]
    }

    open func indexPath(for cell: UITableViewCell) -> IndexPath? {
        cell.superview === self ? cell.displayedIndexPath : nil
    }

    open func reloadData() {
        reloadRevision &+= 1
        sectionRows = nil
        invalidateRowHeights()
        indexPathForSelectedRow = nil
        for indexPath in Array(displayedCells.keys) { recycleCell(at: indexPath) }
        setNeedsLayout()
    }

    open func rectForRow(at indexPath: IndexPath) -> CGRect {
        rowGeometry.frame(for: indexPath)
    }

    open func scrollToRow(at indexPath: IndexPath, at scrollPosition: ScrollPosition, animated: Bool) {
        let geometry = rowGeometry
        let rect = geometry.frame(for: indexPath)
        guard !rect.isEmpty else { return }
        let offset: CGFloat
        switch scrollPosition {
        case .none:
            if rect.minY < bounds.minY { offset = rect.minY }
            else if rect.maxY > bounds.maxY { offset = rect.maxY - bounds.height }
            else { return }
        case .top: offset = rect.minY
        case .middle: offset = rect.midY - bounds.height / 2
        case .bottom: offset = rect.maxY - bounds.height
        }
        setContentOffset(CGPoint(x: 0, y: min(max(0, geometry.height - bounds.height), max(0, offset))), animated: animated)
    }

    open func selectRow(at indexPath: IndexPath?, animated: Bool, scrollPosition: ScrollPosition) {
        if let indexPath, rectForRow(at: indexPath).isEmpty { return }
        if let selected = indexPathForSelectedRow {
            displayedCells[selected]?.setSelected(false, animated: animated)
        }
        indexPathForSelectedRow = indexPath
        if let indexPath {
            displayedCells[indexPath]?.setSelected(true, animated: animated)
            if scrollPosition != .none { scrollToRow(at: indexPath, at: scrollPosition, animated: animated) }
        }
    }

    open func deselectRow(at indexPath: IndexPath, animated: Bool) {
        guard indexPathForSelectedRow == indexPath else { return }
        selectRow(at: nil, animated: animated, scrollPosition: .none)
    }

    func selectPreviewCell(_ cell: UITableViewCell, at indexPath: IndexPath) {
        guard allowsSelection, displayedCells[indexPath] === cell else { return }
        let tableDelegate = delegate as? any UITableViewDelegate
        let revision = reloadRevision
        let selection = tableDelegate == nil ? indexPath : tableDelegate?.tableView(self, willSelectRowAt: indexPath)
        guard let selection, reloadRevision == revision, !rectForRow(at: selection).isEmpty else { return }
        selectRow(at: selection, animated: false, scrollPosition: .none)
        tableDelegate?.tableView(self, didSelectRowAt: selection)
    }

    override var updatesPreviewOnScroll: Bool { true }

    open override func layoutSubviews() {
        super.layoutSubviews()
        let revision = reloadRevision
        if usesAutomaticHeight, measuredWidth != bounds.width {
            measuredHeights.removeAll()
            measuredWidth = bounds.width
        }
        var geometry = rowGeometry
        guard reloadRevision == revision, geometry.height.isFinite else { return }
        var measured: Set<IndexPath> = []
        let anchor = geometry.visibleRows(in: bounds).first
        // Recompute after estimates change so shrinking rows can expose more rows in this frame.
        for _ in 0..<8 {
            contentSize = CGSize(width: bounds.width, height: geometry.height)
            let correction = anchor.map { geometry.frame(for: $0.path).minY - $0.frame.minY } ?? 0
            let offset = min(max(0, (anchor?.viewportTop ?? contentOffset.y) + correction),
                             max(0, geometry.height - bounds.height))
            if contentOffset.y != offset { contentOffset = CGPoint(x: 0, y: offset) }
            guard reloadRevision == revision else { return }
            let visible = geometry.visibleRows(in: bounds)
            let visiblePaths = Set(visible.map(\.path))
            for path in Array(displayedCells.keys) where !visiblePaths.contains(path) { recycleCell(at: path) }
            var resized = false
            for (path, frame, _) in visible {
                let cell: UITableViewCell
                if let displayed = displayedCells[path] {
                    cell = displayed
                } else if let dataSource {
                    cell = dataSource.tableView(self, cellForRowAt: path)
                    guard reloadRevision == revision else { return }
                    precondition(cell.superview == nil, "Provide a separate UITableViewCell for each visible row.")
                    cell.displayedIndexPath = path
                    cell.setSelected(indexPathForSelectedRow == path, animated: false)
                    displayedCells[path] = cell
                    addSubview(cell)
                } else {
                    continue
                }
                cell.frame = frame
                cell.setSeparator(separatorStyle == .none ? nil : separatorColor)
                if usesAutomaticHeight, measured.insert(path).inserted {
                    let height = cell.sizeThatFits(CGSize(width: frame.width, height: .infinity)).height
                    guard reloadRevision == revision else { return }
                    if height.isFinite, height > 0 {
                        let rounded = max(1, ceil(height))
                        resized = resized || rounded != frame.height
                        measuredHeights[path] = rounded
                    }
                }
            }
            if reusableCells.count > visible.count { reusableCells.removeFirst(reusableCells.count - visible.count) }
            guard resized else { return }
            geometry = rowGeometry
        }
        setNeedsLayout()
    }

    private func recycleCell(at path: IndexPath) {
        guard let cell = displayedCells.removeValue(forKey: path) else { return }
        cell.displayedIndexPath = nil
        cell.previewContentID = nil
        cell.removeFromSuperview()
        if cell.reuseIdentifier != nil { reusableCells.append(cell) }
    }
}

private struct TableRowGeometry {
    private struct Section {
        let start: CGFloat
        let end: CGFloat
        let extents: LayoutExtents
    }

    private let sections: [Section]
    private let heights: [IndexPath: CGFloat]
    private let width: CGFloat
    private let estimate: CGFloat
    let height: CGFloat

    init(counts: [Int], width: CGFloat, estimate: CGFloat, heights: [IndexPath: CGFloat]) {
        self.width = width
        self.estimate = estimate
        self.heights = heights
        let bySection = Dictionary(grouping: heights.keys, by: \.section)
        var end: CGFloat = 0
        sections = counts.enumerated().map { section, count in
            let measured = Dictionary(uniqueKeysWithValues: (bySection[section] ?? []).compactMap { path in
                heights[path].map { (path.row, $0) }
            })
            let extents = LayoutExtents(count: count, estimate: estimate, measured: measured)
            let start = end
            end += extents.offset(at: count)
            return Section(start: start, end: end, extents: extents)
        }
        height = end
    }

    func frame(for path: IndexPath) -> CGRect {
        guard path.count == 2, sections.indices.contains(path.section),
              (0..<sections[path.section].extents.count).contains(path.row) else { return .zero }
        let section = sections[path.section]
        return CGRect(x: 0, y: section.start + section.extents.offset(at: path.row),
                      width: width, height: heights[path] ?? estimate)
    }

    func visibleRows(in bounds: CGRect) -> [(path: IndexPath, frame: CGRect, viewportTop: CGFloat)] {
        guard !bounds.isEmpty else { return [] }
        var result: [(IndexPath, CGRect, CGFloat)] = []
        for (sectionIndex, section) in sections.enumerated() {
            guard section.end > bounds.minY else { continue }
            guard section.start < bounds.maxY else { break }
            for row in section.extents.intersecting(from: bounds.minY - section.start, to: bounds.maxY - section.start) {
                let path = IndexPath(row: row, section: sectionIndex)
                result.append((path, frame(for: path), bounds.minY))
            }
        }
        return result
    }
}
#endif
