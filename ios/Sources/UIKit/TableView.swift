#if os(WASI)
import Foundation
import PilotClawRuntime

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
    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String?
    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String?
    func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool
    func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath)
}

extension UITableViewDataSource {
    public func numberOfSections(in tableView: UITableView) -> Int { 1 }
    public func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { nil }
    public func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? { nil }
    public func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool { true }
    public func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath) {
        tableView.declinedPreviewMove = true
    }
}

@MainActor
public protocol UITableViewDelegate: UIScrollViewDelegate {
    func tableView(_ tableView: UITableView, willSelectRowAt indexPath: IndexPath) -> IndexPath?
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath)
    func tableView(_ tableView: UITableView, targetIndexPathForMoveFromRowAt sourceIndexPath: IndexPath,
                   toProposedIndexPath proposedDestinationIndexPath: IndexPath) -> IndexPath
    func tableView(_ tableView: UITableView, leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration?
    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration?
    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat
    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat
    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView?
    func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView?
    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int)
    func tableView(_ tableView: UITableView, willDisplayFooterView view: UIView, forSection section: Int)
    func tableView(_ tableView: UITableView, didEndDisplayingHeaderView view: UIView, forSection section: Int)
    func tableView(_ tableView: UITableView, didEndDisplayingFooterView view: UIView, forSection section: Int)
}

extension UITableViewDelegate {
    public func tableView(_ tableView: UITableView, willSelectRowAt indexPath: IndexPath) -> IndexPath? { indexPath }
    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {}
    public func tableView(_ tableView: UITableView, targetIndexPathForMoveFromRowAt sourceIndexPath: IndexPath,
                          toProposedIndexPath proposedDestinationIndexPath: IndexPath) -> IndexPath {
        proposedDestinationIndexPath
    }
    public func tableView(_ tableView: UITableView, leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? { nil }
    public func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? { nil }
    public func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat { tableView.sectionHeaderHeight }
    public func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat { tableView.sectionFooterHeight }
    public func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? { nil }
    public func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? { nil }
    public func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {}
    public func tableView(_ tableView: UITableView, willDisplayFooterView view: UIView, forSection section: Int) {}
    public func tableView(_ tableView: UITableView, didEndDisplayingHeaderView view: UIView, forSection section: Int) {}
    public func tableView(_ tableView: UITableView, didEndDisplayingFooterView view: UIView, forSection section: Int) {}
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
    open var showsReorderControl = false { didSet { setNeedsLayout() } }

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
    private let selectionFill = UIView()
    private var roundsSelectionTop = false
    private var roundsSelectionBottom = false
    private let separator = UIView()
    private var reorderHandle: ListReorderHandle?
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
        selectionFill.backgroundColor = .systemGray4
        selectionBackground.addSubview(selectionFill)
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
        let width = max(0, size.width - reservedReorderWidth)
        let height = configuredContent.fittedHeight(width: width) ?? {
            let contentSize = contentView.systemLayoutSizeFitting(
                CGSize(width: width, height: 0), withHorizontalFittingPriority: .required,
                verticalFittingPriority: .fittingSizeLevel)
            if contentSize.height > 0 { return contentSize.height }
            let proposal = CGSize(width: max(0, width - 32), height: .infinity)
            return max(44, primaryLabel.sizeThatFits(proposal).height +
                       (secondaryLabel?.sizeThatFits(proposal).height ?? 0) + 16)
        }()
        return CGSize(width: size.width, height: height)
    }

    open override func layoutSubviews() {
        super.layoutSubviews()
        let gripWidth = min(bounds.width, reservedReorderWidth)
        let isRTL = effectiveUserInterfaceLayoutDirection == .rightToLeft
        contentView.frame = CGRect(x: isRTL ? bounds.minX + gripWidth : bounds.minX, y: bounds.minY,
                                   width: bounds.width - gripWidth, height: bounds.height)
        reorderHandle?.frame = CGRect(x: isRTL ? bounds.minX : bounds.maxX - gripWidth, y: bounds.minY,
                                      width: gripWidth, height: bounds.height)
        updateContentConfiguration(force: false)
        configuredContent.layout(in: contentView)
        layoutSelectionBackground()
        let width = max(0, contentView.bounds.width - 32)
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

    private func layoutSelectionBackground() {
        selectionBackground.frame = bounds
        let radius = CGFloat(roundsSelectionTop || roundsSelectionBottom ? 10 : 0)
        // Extend the fill beyond a square edge so only the outside corners of a group are rounded.
        let start = roundsSelectionTop ? 0 : radius
        let end = roundsSelectionBottom ? 0 : radius
        selectionFill.frame = CGRect(x: 0, y: -start, width: bounds.width, height: bounds.height + start + end)
        selectionFill.layer.cornerRadius = radius
        selectionBackground.clipsToBounds = radius > 0
    }

    fileprivate func setSectionAppearance(separator color: UIColor?, roundsTop: Bool, roundsBottom: Bool) {
        separator.backgroundColor = color
        if roundsSelectionTop != roundsTop || roundsSelectionBottom != roundsBottom {
            roundsSelectionTop = roundsTop
            roundsSelectionBottom = roundsBottom
            setNeedsLayout()
        }
    }

    var previewSelection: (table: UITableView, indexPath: IndexPath)? {
        guard let table = superview as? UITableView, table.allowsSelection,
              !table.isEditing || table.allowsSelectionDuringEditing, let displayedIndexPath else { return nil }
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

    private var reservedReorderWidth: CGFloat { reorderHandle?.isHidden == false ? ListReorderHandle.width : 0 }

    fileprivate func resetPreviewReorderHandle() { reorderHandle?.reset() }

    fileprivate func showPreviewReorderHandle(at path: IndexPath, enabled: Bool, rowCount: Int) {
        guard enabled else {
            if let reorderHandle, !reorderHandle.isHidden {
                reorderHandle.isHidden = true
                reorderHandle.reset()
                setNeedsLayout()
            }
            return
        }
        let handle: ListReorderHandle
        if let reorderHandle {
            handle = reorderHandle
        } else {
            handle = ListReorderHandle()
            reorderHandle = handle
            handle.onDrag = { [weak self] phase, point in
                guard let self else { return }
                (superview as? UITableView)?.handlePreviewMove(self, phase: phase, point: point)
            }
            handle.onStep = { [weak self] step in
                guard let self else { return }
                (superview as? UITableView)?.stepPreviewMove(self, by: step)
            }
            addSubview(handle)
        }
        if handle.isHidden {
            handle.isHidden = false
            setNeedsLayout()
        }
        handle.name = previewRowLabel ?? "Row \(path.row + 1)"
        handle.canMoveEarlier = path.row > 0
        handle.canMoveLater = path.row + 1 < rowCount
    }
}

open class UITableView: UIScrollView {
    public enum Style: Int { case plain, grouped, insetGrouped }
    public enum ScrollPosition: Int { case none, top, middle, bottom }
    public enum RowAnimation: Int {
        case fade, right, left, top, bottom, none, middle
        case automatic = 100
    }

    nonisolated public static let automaticDimension: CGFloat = -1
    public let style: Style
    open weak var dataSource: (any UITableViewDataSource)? {
        didSet { reloadData() }
    }
    open override var delegate: (any UIScrollViewDelegate)? {
        didSet {
            if oldValue !== delegate {
                previewRowSwipes.close()
                for cell in displayedCells.values { cell.previewSwipeIDs = nil }
                invalidateSectionAccessories()
            }
        }
    }
    open var tableHeaderView: UIView? {
        didSet { replaceBookend(oldValue, with: tableHeaderView) }
    }
    open var tableFooterView: UIView? {
        didSet { replaceBookend(oldValue, with: tableFooterView) }
    }
    open var sectionHeaderHeight = UITableView.automaticDimension {
        didSet { if oldValue != sectionHeaderHeight { invalidateSectionAccessories() } }
    }
    open var sectionFooterHeight = UITableView.automaticDimension {
        didSet { if oldValue != sectionFooterHeight { invalidateSectionAccessories() } }
    }
    open var sectionHeaderTopPadding: CGFloat = 0 {
        didSet { if oldValue != sectionHeaderTopPadding { setNeedsLayout() } }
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

    private var registeredAccessories: [String: UITableViewHeaderFooterView.Type] = [:]
    private var reusableAccessories: [UITableViewHeaderFooterView] = []
    private var displayedAccessories: [TableSectionAccessory: UIView] = [:]
    private var accessoryDescriptions: [TableSectionAccessory: TableSectionAccessoryDescription]?
    private var accessoryHeights: [TableSectionAccessory: CGFloat] = [:]
    private var accessoryWidth: CGFloat?

    private var registeredCells: [String: UITableViewCell.Type] = [:]
    private var reusableCells: [UITableViewCell] = []
    private var displayedCells: [IndexPath: UITableViewCell] = [:]
    private let sectionBackgrounds = ListSectionBackgrounds()
    private var reconfiguringRow: IndexPath?
    private let previewRowSwipes = ListRowSwipes()
    private var movement: ListMovement?
    private let reorderScroll = ListReorderScroll()
    var declinedPreviewMove = false
    open var allowsSelectionDuringEditing = false
    open var isEditing = false {
        didSet {
            guard isEditing != oldValue else { return }
            cancelPreviewMove()
            previewRowSwipes.close()
            invalidateRowHeights()
        }
    }

    open func setEditing(_ editing: Bool, animated: Bool) { isEditing = editing }

    private var sectionRows: [Int]?
    private var reloadRevision: UInt = 0
    var previewListRevision: UInt { reloadRevision }
    private lazy var listDragDrop = ListDragDrop()
    open weak var dragDelegate: (any UITableViewDragDelegate)? { didSet { updateListDragDrop() } }
    open weak var dropDelegate: (any UITableViewDropDelegate)? { didSet { updateListDragDrop() } }
    open var dragInteractionEnabled = true { didSet { updateListDragDrop() } }
    open var hasActiveDrag: Bool { listDragDrop.hasActiveDrag }
    open var hasActiveDrop: Bool { listDragDrop.hasActiveDrop }

    private func updateListDragDrop() {
        listDragDrop.update(self, dragEnabled: dragInteractionEnabled && dragDelegate != nil, dropEnabled: dropDelegate != nil)
    }
    private var batch = ListBatch()
    let listMotion = ListUpdateMotion()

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
        let counts = sections
        return TableRowGeometry(
            counts: counts, width: bounds.width, style: style, estimate: rowExtent,
            heights: measuredWidth == bounds.width ? measuredHeights : [:],
            accessories: descriptions(for: counts),
            accessoryHeights: accessoryWidth == bounds.width ? accessoryHeights : [:],
            topPadding: finiteHeight(sectionHeaderTopPadding), header: finiteHeight(tableHeaderView?.frame.height ?? 0),
            footer: finiteHeight(tableFooterView?.frame.height ?? 0)
        )
    }

    override var remeasuresPreviewContent: Bool { usesAutomaticHeight }

    private var sections: [Int] {
        if let sectionRows { return sectionRows }
        let revision = reloadRevision
        let rows = querySections()
        if reloadRevision == revision { sectionRows = rows }
        return rows
    }

    private func querySections() -> [Int] {
        guard let dataSource else { return [] }
        let count = max(0, dataSource.numberOfSections(in: self))
        return (0..<count).map { max(0, dataSource.tableView(self, numberOfRowsInSection: $0)) }
    }

    public init(frame: CGRect, style: Style) {
        self.style = style
        super.init(frame: frame)
        backgroundColor = style == .plain ? .systemBackground : .systemGroupedBackground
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
        if let path = reconfiguringRow, let cell = displayedCells[path], cell.reuseIdentifier == identifier {
            return cell
        }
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

    open func register(_ aClass: AnyClass?, forHeaderFooterViewReuseIdentifier identifier: String) {
        let type = aClass as? UITableViewHeaderFooterView.Type
        precondition(aClass == nil || type != nil, "Register a UITableViewHeaderFooterView subclass.")
        registeredAccessories[identifier] = type
        reusableAccessories.removeAll { $0.reuseIdentifier == identifier }
    }

    open func dequeueReusableHeaderFooterView(withIdentifier identifier: String) -> UITableViewHeaderFooterView? {
        if let index = reusableAccessories.lastIndex(where: { $0.reuseIdentifier == identifier }) {
            let view = reusableAccessories.remove(at: index)
            view.prepareForReuse()
            return view
        }
        return registeredAccessories[identifier]?.init(reuseIdentifier: identifier)
    }

    open func headerView(forSection section: Int) -> UITableViewHeaderFooterView? {
        displayedAccessories[.init(section: section, kind: .header)] as? UITableViewHeaderFooterView
    }

    open func footerView(forSection section: Int) -> UITableViewHeaderFooterView? {
        displayedAccessories[.init(section: section, kind: .footer)] as? UITableViewHeaderFooterView
    }

    open func rect(forSection section: Int) -> CGRect { rowGeometry.sectionFrame(at: section) }

    open func rectForHeader(inSection section: Int) -> CGRect {
        rowGeometry.accessoryFrame(.init(section: section, kind: .header))
    }

    open func rectForFooter(inSection section: Int) -> CGRect {
        rowGeometry.accessoryFrame(.init(section: section, kind: .footer))
    }

    open func cellForRow(at indexPath: IndexPath) -> UITableViewCell? {
        displayedCells[indexPath]
    }

    open func indexPath(for cell: UITableViewCell) -> IndexPath? {
        cell.superview === self ? cell.displayedIndexPath : nil
    }

    open func reloadData() {
        cancelPreviewMove()
        _ = listMotion.start(animated: false)
        reloadRevision &+= 1
        sectionRows = nil
        invalidateSectionAccessories()
        invalidateRowHeights()
        indexPathForSelectedRow = nil
        for indexPath in Array(displayedCells.keys) { recycleCell(at: indexPath) }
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

    open func beginUpdates() { startUpdates() }

    open func endUpdates() { finishUpdates(completion: nil) }

    open func insertSections(_ sections: IndexSet, with animation: RowAnimation) {
        updateSections(.insert(Array(sections)), animation: animation)
    }

    open func deleteSections(_ sections: IndexSet, with animation: RowAnimation) {
        updateSections(.delete(Array(sections)), animation: animation)
    }

    open func reloadSections(_ sections: IndexSet, with animation: RowAnimation) {
        updateSections(.reload(Array(sections)), animation: animation)
    }

    open func moveSection(_ section: Int, toSection newSection: Int) {
        updateSections(.move(section, newSection), animation: .automatic)
    }

    open func insertRows(at indexPaths: [IndexPath], with animation: RowAnimation) {
        updateRows(.insert(indexPaths), animation: animation)
    }

    open func deleteRows(at indexPaths: [IndexPath], with animation: RowAnimation) {
        updateRows(.delete(indexPaths), animation: animation)
    }

    open func reloadRows(at indexPaths: [IndexPath], with animation: RowAnimation) {
        updateRows(.reload(indexPaths), animation: animation)
    }

    open func reconfigureRows(at indexPaths: [IndexPath]) {
        updateRows(.reconfigure(indexPaths), animation: .automatic)
    }

    open func moveRow(at indexPath: IndexPath, to newIndexPath: IndexPath) {
        updateRows(.move(indexPath, newIndexPath), animation: .automatic)
    }

    private func startUpdates() {
        let counts = sections
        batch.begin(counts: counts, revision: reloadRevision)
    }

    private func updateSections(_ operation: ListChanges<Int>.Operation, animation: RowAnimation) {
        startUpdates()
        batch.changeSections(operation, animated: animation != .none)
        finishUpdates(completion: nil)
    }

    private func updateRows(_ operation: ListChanges<IndexPath>.Operation, animation: RowAnimation) {
        startUpdates()
        batch.changeItems(operation, animated: animation != .none)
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
        cancelPreviewMove()
        reloadRevision &+= 1
        let revision = reloadRevision
        sectionRows = counts
        previewRowSwipes.close()
        indexPathForSelectedRow = indexPathForSelectedRow.flatMap(mapping.item)
        for path in Array(displayedCells.keys) where mapping.retainedItem(path) == nil { recycleCell(at: path) }
        displayedCells = remapListEntries(displayedCells, by: mapping.retainedItem)
        for (path, cell) in displayedCells {
            cell.displayedIndexPath = path
            cell.previewSwipeIDs = nil
            cell.resetPreviewReorderHandle()
        }
        measuredHeights = remapListEntries(measuredHeights, by: mapping.retainedItem)

        let accessoryPath: (TableSectionAccessory) -> TableSectionAccessory? = { key in
            mapping.retainedSection(key.section).map { .init(section: $0, kind: key.kind) }
        }
        for key in Array(displayedAccessories.keys) where accessoryPath(key) == nil {
            endDisplaying(key)
            guard revision == reloadRevision else { return false }
        }
        displayedAccessories = remapListEntries(displayedAccessories, by: accessoryPath)
        accessoryHeights = remapListEntries(accessoryHeights, by: accessoryPath)
        accessoryDescriptions = nil
        for path in mapping.reconfiguredDestinations {
            reconfigureVisibleRow(at: path, revision: revision)
            guard revision == reloadRevision else { return false }
        }
        let animates = listMotion.start(animated: animated)
        setNeedsLayout()
        layoutIfNeeded()
        return animates && reloadRevision == revision
    }

    private func reconfigureVisibleRow(at path: IndexPath, revision: UInt) {
        guard let cell = displayedCells[path], let dataSource else {
            measuredHeights[path] = nil
            return
        }
        let previous = reconfiguringRow
        reconfiguringRow = path
        defer { reconfiguringRow = previous }
        let updated = dataSource.tableView(self, cellForRowAt: path)
        guard revision == reloadRevision else { return }
        precondition(updated === cell, "Return the existing table cell when reconfiguring a row.")
        cell.setNeedsLayout()
    }

    open func rectForRow(at indexPath: IndexPath) -> CGRect {
        rowGeometry.frame(for: indexPath)
    }

    open func indexPathForRow(at point: CGPoint) -> IndexPath? {
        rowGeometry.visibleRows(in: CGRect(origin: point, size: CGSize(width: 1, height: 1)))
            .first { $0.frame.contains(point) }?.path
    }

    func previewDropDestination(at point: CGPoint) -> IndexPath? {
        if let path = indexPathForRow(at: point) { return path }
        guard bounds.contains(point) else { return nil }
        let geometry = rowGeometry
        let counts = sections
        for (section, count) in counts.enumerated().reversed() where count > 0 {
            let last = geometry.frame(for: IndexPath(row: count - 1, section: section))
            if point.y >= last.maxY, last.maxY <= bounds.maxY,
               geometry.sectionFrame(at: section).maxY > point.y || section == counts.count - 1 {
                return IndexPath(row: count, section: section)
            }
        }
        return nil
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
        guard allowsSelection, !isEditing || allowsSelectionDuringEditing, displayedCells[indexPath] === cell else { return }
        previewRowSwipes.close()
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
        guard batch.depth == 0 else { return }
        let revision = reloadRevision
        if usesAutomaticHeight, measuredWidth != bounds.width {
            measuredHeights.removeAll()
            measuredWidth = bounds.width
        }
        if accessoryWidth != bounds.width {
            accessoryHeights.removeAll()
            accessoryWidth = bounds.width
        }
        var geometry = rowGeometry
        guard reloadRevision == revision, geometry.height.isFinite else { return }
        var measured: Set<IndexPath> = []
        let anchor = geometry.visibleRows(in: bounds).first
        // Recompute after estimates change so shrinking rows can expose more rows in this frame.
        for _ in 0..<8 {
            contentSize = CGSize(width: bounds.width, height: geometry.height)
            let correction = anchor.map {
                $0.viewportTop > 0 ? geometry.frame(for: $0.path).minY - $0.frame.minY : 0
            } ?? 0
            let offset = min(max(0, (anchor?.viewportTop ?? contentOffset.y) + correction),
                             max(0, geometry.height - bounds.height))
            if contentOffset.y != offset { contentOffset = CGPoint(x: 0, y: offset) }
            guard reloadRevision == revision else { return }
            sectionBackgrounds.display(geometry.visibleBackgrounds(in: bounds), in: self)
            let visible = geometry.visibleRows(in: bounds)
            let visiblePaths = Set(visible.map(\.path))
            for path in Array(displayedCells.keys) where !visiblePaths.contains(path) && movement?.source != path {
                recycleCell(at: path)
            }
            var resized = false
            var insertedCell = false
            for (path, frame, _) in visible {
                let cell: UITableViewCell
                if let displayed = displayedCells[path] {
                    cell = displayed
                } else if let dataSource {
                    cell = dataSource.tableView(self, cellForRowAt: path)
                    guard reloadRevision == revision else { return }
                    precondition(cell.superview == nil, "Provide a separate UITableViewCell for each visible row.")
                    cell.displayedIndexPath = path
                    cell.previewListTransitionID = Preview.allocateViewID()
                    cell.setSelected(indexPathForSelectedRow == path, animated: false)
                    displayedCells[path] = cell
                    insertedCell = true
                    addSubview(cell)
                } else {
                    continue
                }
                cell.frame = frame
                let canReorder = isEditing && cell.showsReorderControl && dataSource?.tableView(self, canMoveRowAt: path) == true
                guard reloadRevision == revision else { return }
                cell.showPreviewReorderHandle(at: path, enabled: canReorder, rowCount: numberOfRows(inSection: path.section))
                if let movement, movement.source != path, movement.slot(for: path) != path {
                    let source = geometry.frame(for: movement.source)
                    cell.frame.origin.y += movement.source < path ? -source.height : source.height
                }
                let isLast = geometry.isLastRow(path)
                let hidesSeparator = separatorStyle == .none || (style != .plain && isLast)
                cell.setSectionAppearance(separator: hidesSeparator ? nil : separatorColor,
                                          roundsTop: style == .insetGrouped && path.row == 0,
                                          roundsBottom: style == .insetGrouped && isLast)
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
            orderListCells(visible.compactMap { displayedCells[$0.path] })
            let accessoriesResized = layoutSectionAccessories(using: geometry, revision: revision, afterCells: insertedCell)
            guard reloadRevision == revision else { return }
            resized = resized || accessoriesResized
            if let movement, let cell = displayedCells[movement.source] {
                var frame = geometry.frame(for: movement.source)
                frame.origin.y = movement.position.y - frame.height / 2
                cell.frame = frame
                bringSubviewToFront(cell)
            }
            if reusableCells.count > visible.count { reusableCells.removeFirst(reusableCells.count - visible.count) }
            guard resized else { return }
            geometry = rowGeometry
        }
        setNeedsLayout()
    }

    private func finiteHeight(_ value: CGFloat) -> CGFloat {
        value.isFinite ? max(0, value) : 0
    }

    private func replaceBookend(_ old: UIView?, with new: UIView?) {
        guard old !== new else { return }
        old?.removeFromSuperview()
        if let new { addSubview(new) }
        setNeedsLayout()
    }

    private func invalidateSectionAccessories() {
        accessoryDescriptions = nil
        accessoryHeights.removeAll()
        for accessory in Array(displayedAccessories.keys) { endDisplaying(accessory) }
        setNeedsLayout()
    }

    private func descriptions(for counts: [Int]) -> [TableSectionAccessory: TableSectionAccessoryDescription] {
        if let accessoryDescriptions { return accessoryDescriptions }
        let revision = reloadRevision
        let delegate = self.delegate as? any UITableViewDelegate
        var descriptions: [TableSectionAccessory: TableSectionAccessoryDescription] = [:]
        for section in counts.indices {
            let header = dataSource?.tableView(self, titleForHeaderInSection: section)
            let footer = dataSource?.tableView(self, titleForFooterInSection: section)
            let headerHeight = delegate?.tableView(self, heightForHeaderInSection: section) ?? sectionHeaderHeight
            let footerHeight = delegate?.tableView(self, heightForFooterInSection: section) ?? sectionFooterHeight
            descriptions[.init(section: section, kind: .header)] = .init(title: header, height: headerHeight)
            descriptions[.init(section: section, kind: .footer)] = .init(title: footer, height: footerHeight)
        }
        if reloadRevision == revision { accessoryDescriptions = descriptions }
        return descriptions
    }

    private func layoutSectionAccessories(using geometry: TableRowGeometry, revision: UInt, afterCells: Bool) -> Bool {
        tableHeaderView?.frame = geometry.tableHeader
        tableFooterView?.frame = geometry.tableFooter
        let candidates = geometry.visibleAccessories(in: bounds)
        let visible = Set(candidates.map(\.accessory))
        for key in Array(displayedAccessories.keys) where !visible.contains(key) {
            endDisplaying(key)
            guard revision == reloadRevision else { return false }
        }

        var resized = false
        let descriptions = descriptions(for: sections)
        let delegate = self.delegate as? any UITableViewDelegate
        for (key, frame) in candidates {
            guard let description = descriptions[key], description.automatic || finiteHeight(description.height) > 0 else { continue }
            let existing = displayedAccessories[key]
            if existing == nil && accessoryHeights[key] == 0 { continue }
            let view = existing ?? makeAccessory(key, title: description.title, delegate: delegate)
            guard revision == reloadRevision else { return false }
            if description.automatic, accessoryHeights[key] == nil {
                let height = view.map { reserveHeight(for: $0, width: frame.width, kind: key.kind) } ?? 0
                accessoryHeights[key] = height
                resized = resized || height != frame.height
            }
            guard let view, frame.height > 0 else {
                // Retain the newly requested view until the geometry pass assigns its measured frame.
                if let view { displayedAccessories[key] = view }
                continue
            }
            view.frame = frame
            if view.superview == nil {
                displayedAccessories[key] = view
                addSubview(view)
                switch key.kind {
                case .header: delegate?.tableView(self, willDisplayHeaderView: view, forSection: key.section)
                case .footer: delegate?.tableView(self, willDisplayFooterView: view, forSection: key.section)
                }
                guard revision == reloadRevision else { return false }
            } else if afterCells {
                addSubview(view)
            }
        }
        if reusableAccessories.count > candidates.count {
            reusableAccessories.removeFirst(reusableAccessories.count - candidates.count)
        }
        return resized
    }

    private func makeAccessory(_ key: TableSectionAccessory, title: String?,
                               delegate: (any UITableViewDelegate)?) -> UIView? {
        let custom = switch key.kind {
        case .header: delegate?.tableView(self, viewForHeaderInSection: key.section)
        case .footer: delegate?.tableView(self, viewForFooterInSection: key.section)
        }
        if let custom {
            precondition(custom.superview == nil, "Provide a separate view for each visible section header or footer.")
            return custom
        }
        guard let title else { return nil }
        let view = UITableViewHeaderFooterView(reuseIdentifier: nil)
        var configuration = view.defaultContentConfiguration()
        configuration.text = title
        if style != .plain {
            view.backgroundColor = nil
            configuration.textProperties.color = UIColor.label.withAlphaComponent(0.65)
            configuration.textProperties.font = .systemFont(ofSize: 13, weight: key.kind == .header ? .semibold : .regular)
        } else if key.kind == .footer {
            configuration.textProperties.font = .systemFont(ofSize: 13)
        }
        view.contentConfiguration = configuration
        return view
    }

    private func reserveHeight(for view: UIView, width: CGFloat, kind: TableSectionAccessory.Kind) -> CGFloat {
        let fitting = view.sizeThatFits(CGSize(width: width, height: .infinity)).height
        if fitting.isFinite, fitting > 0 { return ceil(fitting) }
        let constrained = view.systemLayoutSizeFitting(
            CGSize(width: width, height: 0), withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel).height
        return constrained.isFinite && constrained > 0 ? ceil(constrained) : kind.estimate
    }

    private func endDisplaying(_ key: TableSectionAccessory) {
        guard let view = displayedAccessories.removeValue(forKey: key) else { return }
        let wasAttached = view.superview === self
        view.removeFromSuperview()
        if let reusable = view as? UITableViewHeaderFooterView, let identifier = reusable.reuseIdentifier,
           registeredAccessories[identifier] == Swift.type(of: reusable) {
            reusableAccessories.append(reusable)
        }
        guard wasAttached, let delegate = delegate as? any UITableViewDelegate else { return }
        switch key.kind {
        case .header: delegate.tableView(self, didEndDisplayingHeaderView: view, forSection: key.section)
        case .footer: delegate.tableView(self, didEndDisplayingFooterView: view, forSection: key.section)
        }
    }

    func previewSwipeRows() -> [ObjectIdentifier: ListSwipeRow] {
        guard !isEditing else { return [:] }
        guard let delegate = delegate as? any UITableViewDelegate else {
            previewRowSwipes.close()
            return [:]
        }
        return previewRowSwipes.rows(in: self, cells: visibleCells, indexPath: { cell in
            self.delegate === delegate ? self.indexPath(for: cell) : nil
        }) { _, path, edge in
            switch edge {
            case .leading: delegate.tableView(self, leadingSwipeActionsConfigurationForRowAt: path)
            case .trailing: delegate.tableView(self, trailingSwipeActionsConfigurationForRowAt: path)
            }
        }
    }

    fileprivate func handlePreviewMove(_ cell: UITableViewCell, phase: GestureEvent.Phase, point: CGPoint) {
        if phase == .cancelled {
            cancelPreviewMove()
            return
        }
        guard let path = indexPath(for: cell), isEditing, cell.showsReorderControl else { return }
        if movement == nil, phase == .changed {
            beginPreviewMove(cell, at: path, position: point)
        }
        guard movement?.source == path else { return }
        updatePreviewMove(position: point, proposed: previewTarget(at: point))
        if phase == .ended {
            finishPreviewMove()
        } else if movement?.source == path {
            reorderScroll.track(point, in: self, axis: .vertical) { [weak self] next in
                guard let self else { return }
                updatePreviewMove(position: next, proposed: previewTarget(at: next))
            }
        }
    }

    private func previewTarget(at point: CGPoint) -> IndexPath? {
        guard bounds.contains(point) else { return nil }
        return indexPathForRow(at: point) ?? rowGeometry.visibleRows(in: bounds).min {
            abs($0.frame.midY - point.y) < abs($1.frame.midY - point.y)
        }?.path
    }

    fileprivate func stepPreviewMove(_ cell: UITableViewCell, by step: Int) {
        guard movement == nil, let path = indexPath(for: cell), isEditing, cell.showsReorderControl else { return }
        let target = IndexPath(row: path.row + step, section: path.section)
        let frame = rectForRow(at: target)
        guard !frame.isEmpty else { return }
        let point = CGPoint(x: frame.midX, y: frame.midY)
        beginPreviewMove(cell, at: path, position: point)
        updatePreviewMove(position: point, proposed: target)
        finishPreviewMove()
    }

    private func beginPreviewMove(_ cell: UITableViewCell, at path: IndexPath, position: CGPoint) {
        let revision = reloadRevision
        guard batch.depth == 0, dataSource?.tableView(self, canMoveRowAt: path) == true,
              revision == reloadRevision, displayedCells[path] === cell, isEditing else { return }
        movement = ListMovement(source: path, target: path, position: position)
        cell.previewIsMoving = true
    }

    private func updatePreviewMove(position: CGPoint, proposed: IndexPath?) {
        guard var move = movement else { return }
        let revision = reloadRevision
        let target = proposed.map { path in
            (delegate as? any UITableViewDelegate)?.tableView(self, targetIndexPathForMoveFromRowAt: move.source,
                                                            toProposedIndexPath: path) ?? path
        }
        guard reloadRevision == revision, movement?.source == move.source else { return }
        move.target = target.flatMap { move.accepts($0, counts: sections) ? $0 : nil }
        move.position = position
        movement = move
        setNeedsLayout()
    }

    private func cancelPreviewMove() {
        reorderScroll.stop()
        guard let move = movement else { return }
        movement = nil
        displayedCells[move.source]?.previewIsMoving = false
        setNeedsLayout()
    }

    private func finishPreviewMove() {
        guard let move = movement else { return }
        cancelPreviewMove()
        guard let target = move.target, target != move.source, let dataSource else { return }
        let before = sections
        let revision = reloadRevision
        declinedPreviewMove = false
        dataSource.tableView(self, moveRowAt: move.source, to: target)
        guard reloadRevision == revision, !declinedPreviewMove else { return }
        let after = querySections()
        guard reloadRevision == revision else { return }
        guard let mapping = move.mapping(before: before, after: after, revision: revision) else { reloadData(); return }
        _ = applyListUpdate(mapping, counts: after, animated: true)
    }

    private func recycleCell(at path: IndexPath) {
        guard let cell = displayedCells.removeValue(forKey: path) else { return }
        previewRowSwipes.close(for: cell)
        cell.resetPreviewReorderHandle()
        cell.displayedIndexPath = nil
        cell.resetPreviewListIdentity()
        cell.removeFromSuperview()
        if cell.reuseIdentifier != nil { reusableCells.append(cell) }
    }
}

private struct TableSectionAccessory: Hashable {
    enum Kind: CaseIterable {
        case header, footer

        var estimate: CGFloat { self == .header ? 34 : 28 }
    }

    let section: Int
    let kind: Kind
}

private struct TableSectionAccessoryDescription {
    let title: String?
    let height: CGFloat
    var automatic: Bool { height == UITableView.automaticDimension }
}

private struct TableRowGeometry {
    private struct Section {
        let start: CGFloat
        let end: CGFloat
        let rowsStart: CGFloat
        let header: CGRect
        let footer: CGRect
        let extents: LayoutExtents
    }

    private let sections: [Section]
    private let heights: [IndexPath: CGFloat]
    private let width: CGFloat
    private let style: UITableView.Style
    private let inset: CGFloat
    private let estimate: CGFloat
    let height: CGFloat
    let tableHeader: CGRect
    let tableFooter: CGRect

    init(counts: [Int], width: CGFloat, style: UITableView.Style, estimate: CGFloat, heights: [IndexPath: CGFloat],
         accessories: [TableSectionAccessory: TableSectionAccessoryDescription],
         accessoryHeights: [TableSectionAccessory: CGFloat], topPadding: CGFloat, header: CGFloat, footer: CGFloat) {
        self.width = width
        self.style = style
        let inset = style == .insetGrouped ? min(20, width / 4) : 0
        self.inset = inset
        let rowWidth = max(0, width - 2 * inset)
        let groupSpacing: CGFloat = style == .plain ? 0 : 10
        self.estimate = estimate
        self.heights = heights
        let bySection = Dictionary(grouping: heights.keys, by: \.section)
        tableHeader = CGRect(x: 0, y: 0, width: width, height: header)
        func accessoryHeight(_ section: Int, _ kind: TableSectionAccessory.Kind) -> CGFloat {
            let accessory = TableSectionAccessory(section: section, kind: kind)
            guard let description = accessories[accessory] else { return 0 }
            if description.automatic { return accessoryHeights[accessory] ?? (description.title == nil ? 0 : kind.estimate) }
            return description.height.isFinite ? max(0, description.height) : 0
        }
        var end = header
        sections = counts.enumerated().map { section, count in
            let measured = Dictionary(uniqueKeysWithValues: (bySection[section] ?? []).compactMap { path in
                heights[path].map { (path.row, $0) }
            })
            let extents = LayoutExtents(count: count, estimate: estimate, measured: measured)
            let start = end
            let headerHeight = accessoryHeight(section, .header)
            let footerHeight = accessoryHeight(section, .footer)
            let sectionSpacing = count > 0 || headerHeight > 0 || footerHeight > 0 ? groupSpacing : 0
            let paddedStart = start + sectionSpacing + (headerHeight > 0 ? topPadding : 0)
            let header = CGRect(x: inset, y: paddedStart, width: rowWidth, height: headerHeight)
            let rowsEnd = header.maxY + extents.offset(at: count)
            let footer = CGRect(x: inset, y: rowsEnd, width: rowWidth, height: footerHeight)
            end = footer.maxY + sectionSpacing
            return Section(start: start, end: end, rowsStart: header.maxY, header: header, footer: footer, extents: extents)
        }
        tableFooter = CGRect(x: 0, y: end, width: width, height: footer)
        height = tableFooter.maxY
    }

    func frame(for path: IndexPath) -> CGRect {
        guard path.count == 2, sections.indices.contains(path.section),
              (0..<sections[path.section].extents.count).contains(path.row) else { return .zero }
        let section = sections[path.section]
        return CGRect(x: inset, y: section.rowsStart + section.extents.offset(at: path.row),
                      width: max(0, width - 2 * inset), height: heights[path] ?? estimate)
    }

    func isLastRow(_ path: IndexPath) -> Bool {
        path.row == sections[path.section].extents.count - 1
    }

    func visibleBackgrounds(in bounds: CGRect) -> [Int: ListSectionBackground] {
        guard style != .plain, !bounds.isEmpty else { return [:] }
        var backgrounds: [Int: ListSectionBackground] = [:]
        for (index, section) in sections.enumerated() {
            guard section.end > bounds.minY else { continue }
            guard section.start < bounds.maxY else { break }
            let rows = CGRect(x: inset, y: section.rowsStart, width: max(0, width - 2 * inset),
                              height: section.footer.minY - section.rowsStart)
            if rows.intersects(bounds) {
                backgrounds[index] = ListSectionBackground(frame: rows, rows: rows, rowColor: .secondarySystemGroupedBackground,
                                                           cornerRadius: style == .insetGrouped ? 10 : 0)
            }
        }
        return backgrounds
    }

    func sectionFrame(at index: Int) -> CGRect {
        guard sections.indices.contains(index) else { return .zero }
        let section = sections[index]
        return CGRect(x: 0, y: section.start, width: width, height: section.end - section.start)
    }

    func accessoryFrame(_ accessory: TableSectionAccessory) -> CGRect {
        guard sections.indices.contains(accessory.section) else { return .zero }
        let section = sections[accessory.section]
        return accessory.kind == .header ? section.header : section.footer
    }

    func visibleAccessories(in bounds: CGRect) -> [(accessory: TableSectionAccessory, frame: CGRect)] {
        guard !bounds.isEmpty else { return [] }
        var result: [(TableSectionAccessory, CGRect)] = []
        for (index, section) in sections.enumerated() {
            if section.end < bounds.minY { continue }
            if section.start >= bounds.maxY { break }
            var header = section.header
            var footer = section.footer
            if style == .plain {
                header.origin.y = min(max(header.minY, bounds.minY), footer.minY - header.height)
                footer.origin.y = max(min(footer.minY, bounds.maxY - footer.height), section.header.maxY)
            }
            for (kind, frame) in [(TableSectionAccessory.Kind.header, header), (.footer, footer)]
                where frame.maxY >= bounds.minY && frame.minY < bounds.maxY {
                result.append((.init(section: index, kind: kind), frame))
            }
        }
        return result
    }

    func visibleRows(in bounds: CGRect) -> [(path: IndexPath, frame: CGRect, viewportTop: CGFloat)] {
        guard !bounds.isEmpty else { return [] }
        var result: [(IndexPath, CGRect, CGFloat)] = []
        for (sectionIndex, section) in sections.enumerated() {
            guard section.end > bounds.minY else { continue }
            guard section.start < bounds.maxY else { break }
            for row in section.extents.intersecting(from: bounds.minY - section.rowsStart, to: bounds.maxY - section.rowsStart) {
                let path = IndexPath(row: row, section: sectionIndex)
                result.append((path, frame(for: path), bounds.minY))
            }
        }
        return result
    }
}
#endif
