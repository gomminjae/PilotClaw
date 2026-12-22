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

    open override func layoutSubviews() {
        super.layoutSubviews()
        contentView.frame = bounds
        updateContentConfiguration(force: false)
        configuredContent.layout(in: contentView)
        selectionBackground.frame = bounds
        let width = max(0, bounds.width - 32)
        let lineHeight = min(bounds.height, 24)
        var top = (bounds.height - lineHeight) / 2
        if let secondaryLabel, secondaryLabel.text?.isEmpty == false {
            let detailHeight = min(16, max(0, bounds.height - lineHeight))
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

    public let style: Style
    open weak var dataSource: (any UITableViewDataSource)? {
        didSet { reloadData() }
    }
    open var rowHeight: CGFloat = 44 {
        didSet { if rowHeight != oldValue { setNeedsLayout() } }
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

    private var rowExtent: CGFloat { rowHeight.isFinite && rowHeight > 0 ? rowHeight : 44 }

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
        indexPathForSelectedRow = nil
        for indexPath in Array(displayedCells.keys) { recycleCell(at: indexPath) }
        setNeedsLayout()
    }

    open func rectForRow(at indexPath: IndexPath) -> CGRect {
        guard indexPath.count == 2 else { return .zero }
        let rows = sections
        guard rows.indices.contains(indexPath.section), (0..<rows[indexPath.section]).contains(indexPath.row) else {
            return .zero
        }
        let prior = rows.prefix(indexPath.section).reduce(CGFloat(0)) { $0 + CGFloat($1) }
        return CGRect(x: 0, y: (prior + CGFloat(indexPath.row)) * rowExtent,
                      width: bounds.width, height: rowExtent)
    }

    open func scrollToRow(at indexPath: IndexPath, at scrollPosition: ScrollPosition, animated: Bool) {
        let rect = rectForRow(at: indexPath)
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
        let height = sections.reduce(CGFloat(0)) { $0 + CGFloat($1) * rowExtent }
        setContentOffset(CGPoint(x: 0, y: min(max(0, height - bounds.height), max(0, offset))), animated: animated)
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
        let rows = sections
        let height = rowExtent
        let total = rows.reduce(CGFloat(0)) { $0 + CGFloat($1) * height }
        guard reloadRevision == revision, total.isFinite else { return }
        contentSize = CGSize(width: bounds.width, height: total)
        let offset = min(max(0, contentOffset.y), max(0, total - bounds.height))
        if contentOffset.y != offset { contentOffset = CGPoint(x: 0, y: offset) }
        guard reloadRevision == revision else { return }

        let visible = visibleRows(sections: rows, rowHeight: height)
        let visiblePaths = Set(visible.map(\.path))
        for indexPath in Array(displayedCells.keys) where !visiblePaths.contains(indexPath) {
            recycleCell(at: indexPath)
        }
        for (indexPath, frame) in visible {
            if let cell = displayedCells[indexPath] {
                cell.frame = frame
                cell.setSeparator(separatorStyle == .none ? nil : separatorColor)
            } else if let dataSource {
                let cell = dataSource.tableView(self, cellForRowAt: indexPath)
                guard reloadRevision == revision else { return }
                precondition(cell.superview == nil, "Provide a separate UITableViewCell for each visible row.")
                cell.frame = frame
                cell.displayedIndexPath = indexPath
                cell.setSelected(indexPathForSelectedRow == indexPath, animated: false)
                cell.setSeparator(separatorStyle == .none ? nil : separatorColor)
                displayedCells[indexPath] = cell
                addSubview(cell)
            }
        }
        if reusableCells.count > visible.count {
            reusableCells.removeFirst(reusableCells.count - visible.count)
        }
    }

    private func visibleRows(sections: [Int], rowHeight: CGFloat) -> [(path: IndexPath, frame: CGRect)] {
        guard !bounds.isEmpty else { return [] }
        var result: [(IndexPath, CGRect)] = []
        var sectionTop: CGFloat = 0
        for (section, count) in sections.enumerated() {
            let top = sectionTop
            sectionTop += CGFloat(count) * rowHeight
            guard sectionTop > bounds.minY else { continue }
            guard top < bounds.maxY else { break }
            let start = Int(exactly: max(0, (bounds.minY - top) / rowHeight).rounded(.down)) ?? count
            let end = min(count, Int(exactly: ((bounds.maxY - top) / rowHeight).rounded(.up)) ?? count)
            guard start < end else { continue }
            for row in start..<end {
                let path = IndexPath(row: row, section: section)
                let frame = CGRect(x: 0, y: top + CGFloat(row) * rowHeight, width: bounds.width, height: rowHeight)
                result.append((path, frame))
            }
        }
        return result
    }

    private func recycleCell(at path: IndexPath) {
        guard let cell = displayedCells.removeValue(forKey: path) else { return }
        cell.displayedIndexPath = nil
        cell.previewContentID = nil
        cell.removeFromSuperview()
        if cell.reuseIdentifier != nil { reusableCells.append(cell) }
    }
}
#endif
