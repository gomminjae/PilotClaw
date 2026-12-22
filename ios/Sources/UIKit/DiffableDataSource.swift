#if os(WASI)
import Foundation

public struct NSDiffableDataSourceSnapshot<SectionIdentifierType: Hashable & Sendable, ItemIdentifierType: Hashable & Sendable>: Sendable {
    private struct Section: Sendable {
        let identifier: SectionIdentifierType
        var items: [ItemIdentifierType] = []
    }

    private var sections: [Section] = []

    public init() {}

    public var numberOfSections: Int { sections.count }
    public var numberOfItems: Int { sections.reduce(0) { $0 + $1.items.count } }
    public var sectionIdentifiers: [SectionIdentifierType] { sections.map(\.identifier) }
    public var itemIdentifiers: [ItemIdentifierType] { sections.flatMap(\.items) }

    public func indexOfSection(_ identifier: SectionIdentifierType) -> Int? {
        sections.firstIndex { $0.identifier == identifier }
    }

    public func indexOfItem(_ identifier: ItemIdentifierType) -> Int? {
        itemIdentifiers.firstIndex(of: identifier)
    }

    public func sectionIdentifier(containingItem identifier: ItemIdentifierType) -> SectionIdentifierType? {
        indexPath(for: identifier).flatMap { sectionIdentifier(at: $0.section) }
    }

    public func itemIdentifiers(inSection identifier: SectionIdentifierType) -> [ItemIdentifierType] {
        guard let section = indexOfSection(identifier) else { return [] }
        return sections[section].items
    }

    public func numberOfItems(inSection identifier: SectionIdentifierType) -> Int {
        itemIdentifiers(inSection: identifier).count
    }

    public mutating func appendSections(_ identifiers: [SectionIdentifierType]) {
        let existing = Set(sectionIdentifiers)
        precondition(Set(identifiers).count == identifiers.count && existing.isDisjoint(with: identifiers),
                     "Section identifiers must be unique in the snapshot.")
        sections.append(contentsOf: identifiers.map { Section(identifier: $0) })
    }

    public mutating func deleteSections(_ identifiers: [SectionIdentifierType]) {
        let removed = Set(identifiers)
        sections.removeAll { removed.contains($0.identifier) }
    }

    public mutating func appendItems(_ identifiers: [ItemIdentifierType], toSection sectionIdentifier: SectionIdentifierType? = nil) {
        requireNewItems(identifiers)
        let index = sectionIdentifier.map { indexOfSection($0) } ?? sections.indices.last
        guard let index else { preconditionFailure("Append items to an existing section.") }
        sections[index].items.append(contentsOf: identifiers)
    }

    public mutating func insertItems(_ identifiers: [ItemIdentifierType], beforeItem beforeIdentifier: ItemIdentifierType) {
        insert(identifiers, relativeTo: beforeIdentifier, after: false)
    }

    public mutating func insertItems(_ identifiers: [ItemIdentifierType], afterItem afterIdentifier: ItemIdentifierType) {
        insert(identifiers, relativeTo: afterIdentifier, after: true)
    }

    public mutating func deleteItems(_ identifiers: [ItemIdentifierType]) {
        let removed = Set(identifiers)
        for index in sections.indices { sections[index].items.removeAll { removed.contains($0) } }
    }

    public mutating func moveItem(_ identifier: ItemIdentifierType, beforeItem toIdentifier: ItemIdentifierType) {
        move(identifier, relativeTo: toIdentifier, after: false)
    }

    public mutating func moveItem(_ identifier: ItemIdentifierType, afterItem toIdentifier: ItemIdentifierType) {
        move(identifier, relativeTo: toIdentifier, after: true)
    }

    private func requireNewItems(_ identifiers: [ItemIdentifierType]) {
        let existing = Set(itemIdentifiers)
        precondition(Set(identifiers).count == identifiers.count && existing.isDisjoint(with: identifiers),
                     "Item identifiers must be unique in the snapshot.")
    }

    private mutating func insert(_ identifiers: [ItemIdentifierType], relativeTo target: ItemIdentifierType, after: Bool) {
        requireNewItems(identifiers)
        guard let destination = indexPath(for: target) else { preconditionFailure("Insert relative to an existing item.") }
        sections[destination.section].items.insert(contentsOf: identifiers, at: destination.item + (after ? 1 : 0))
    }

    private mutating func move(_ identifier: ItemIdentifierType, relativeTo target: ItemIdentifierType, after: Bool) {
        guard identifier != target else { return }
        guard let origin = indexPath(for: identifier), indexPath(for: target) != nil else {
            preconditionFailure("Move between existing items.")
        }
        sections[origin.section].items.remove(at: origin.item)
        insert([identifier], relativeTo: target, after: after)
    }

    fileprivate mutating func replaceItems(_ identifiers: [ItemIdentifierType], in section: SectionIdentifierType) {
        if let index = indexOfSection(section) {
            sections[index].items.removeAll()
        } else {
            appendSections([section])
        }
        appendItems(identifiers, toSection: section)
    }

    fileprivate func sectionIdentifier(at index: Int) -> SectionIdentifierType? {
        sections.indices.contains(index) ? sections[index].identifier : nil
    }

    fileprivate func itemCount(at section: Int) -> Int {
        sections.indices.contains(section) ? sections[section].items.count : 0
    }

    fileprivate func itemIdentifier(at path: IndexPath) -> ItemIdentifierType? {
        guard path.count == 2, (0..<itemCount(at: path.section)).contains(path.item) else { return nil }
        return sections[path.section].items[path.item]
    }

    fileprivate func indexPath(for identifier: ItemIdentifierType) -> IndexPath? {
        for (section, entry) in sections.enumerated() {
            if let item = entry.items.firstIndex(of: identifier) { return IndexPath(item: item, section: section) }
        }
        return nil
    }
}

@MainActor
open class UITableViewDiffableDataSource<SectionIdentifierType: Hashable & Sendable, ItemIdentifierType: Hashable & Sendable>: NSObject, UITableViewDataSource {
    public typealias CellProvider = (_ tableView: UITableView, _ indexPath: IndexPath, _ itemIdentifier: ItemIdentifierType) -> UITableViewCell?

    private weak var tableView: UITableView?
    private let cellProvider: CellProvider
    private var current = NSDiffableDataSourceSnapshot<SectionIdentifierType, ItemIdentifierType>()

    public init(tableView: UITableView, cellProvider: @escaping CellProvider) {
        self.tableView = tableView
        self.cellProvider = cellProvider
        super.init()
        tableView.dataSource = self
    }

    open func snapshot() -> NSDiffableDataSourceSnapshot<SectionIdentifierType, ItemIdentifierType> { current }
    open func sectionIdentifier(for index: Int) -> SectionIdentifierType? { current.sectionIdentifier(at: index) }
    open func index(for sectionIdentifier: SectionIdentifierType) -> Int? { current.indexOfSection(sectionIdentifier) }
    open func itemIdentifier(for indexPath: IndexPath) -> ItemIdentifierType? { current.itemIdentifier(at: indexPath) }
    open func indexPath(for itemIdentifier: ItemIdentifierType) -> IndexPath? { current.indexPath(for: itemIdentifier) }

    open func apply(
        _ snapshot: NSDiffableDataSourceSnapshot<SectionIdentifierType, ItemIdentifierType>,
        animatingDifferences: Bool = true,
        completion: (() -> Void)? = nil
    ) {
        let selection = tableView?.indexPathForSelectedRow.flatMap { current.itemIdentifier(at: $0) }
        current = snapshot
        if let tableView, tableView.dataSource === self {
            tableView.reloadData()
            if let selection, let path = snapshot.indexPath(for: selection) {
                tableView.selectRow(at: path, animated: false, scrollPosition: .none)
            }
            tableView.layoutIfNeeded()
        }
        completion?()
    }

    open func apply(
        _ snapshot: NSDiffableDataSourceSnapshot<SectionIdentifierType, ItemIdentifierType>,
        animatingDifferences: Bool = true
    ) async {
        apply(snapshot, animatingDifferences: animatingDifferences, completion: nil)
    }

    open func applySnapshotUsingReloadData(
        _ snapshot: NSDiffableDataSourceSnapshot<SectionIdentifierType, ItemIdentifierType>,
        completion: (() -> Void)? = nil
    ) {
        apply(snapshot, animatingDifferences: false, completion: completion)
    }

    open func applySnapshotUsingReloadData(_ snapshot: NSDiffableDataSourceSnapshot<SectionIdentifierType, ItemIdentifierType>) async {
        apply(snapshot, animatingDifferences: false, completion: nil)
    }

    open func numberOfSections(in tableView: UITableView) -> Int { current.numberOfSections }

    open func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        current.itemCount(at: section)
    }

    open func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let identifier = itemIdentifier(for: indexPath),
              let cell = cellProvider(tableView, indexPath, identifier) else {
            preconditionFailure("The cell provider must return a cell for every item in the snapshot.")
        }
        return cell
    }
}

@MainActor
open class UICollectionViewDiffableDataSource<SectionIdentifierType: Hashable & Sendable, ItemIdentifierType: Hashable & Sendable>: NSObject, UICollectionViewDataSource {
    public typealias CellProvider = (_ collectionView: UICollectionView, _ indexPath: IndexPath, _ itemIdentifier: ItemIdentifierType) -> UICollectionViewCell?
    public typealias SupplementaryViewProvider = (UICollectionView, String, IndexPath) -> UICollectionReusableView?

    open var supplementaryViewProvider: SupplementaryViewProvider?

    private weak var collectionView: UICollectionView?
    private let cellProvider: CellProvider
    private var current = NSDiffableDataSourceSnapshot<SectionIdentifierType, ItemIdentifierType>()
    private var sectionSnapshots: [SectionIdentifierType: NSDiffableDataSourceSectionSnapshot<ItemIdentifierType>] = [:]

    public init(collectionView: UICollectionView, cellProvider: @escaping CellProvider) {
        self.collectionView = collectionView
        self.cellProvider = cellProvider
        super.init()
        collectionView.dataSource = self
    }

    open func snapshot() -> NSDiffableDataSourceSnapshot<SectionIdentifierType, ItemIdentifierType> { current }
    open func sectionIdentifier(for index: Int) -> SectionIdentifierType? { current.sectionIdentifier(at: index) }
    open func index(for sectionIdentifier: SectionIdentifierType) -> Int? { current.indexOfSection(sectionIdentifier) }
    open func itemIdentifier(for indexPath: IndexPath) -> ItemIdentifierType? { current.itemIdentifier(at: indexPath) }
    open func indexPath(for itemIdentifier: ItemIdentifierType) -> IndexPath? { current.indexPath(for: itemIdentifier) }

    open func apply(
        _ snapshot: NSDiffableDataSourceSnapshot<SectionIdentifierType, ItemIdentifierType>,
        animatingDifferences: Bool = true,
        completion: (() -> Void)? = nil
    ) {
        let retained = sectionSnapshots.filter { section, tree in
            snapshot.indexOfSection(section) != nil && snapshot.itemIdentifiers(inSection: section) == tree.visibleItems
        }
        update(snapshot, sectionSnapshots: retained, completion: completion)
    }

    public func snapshot(for section: SectionIdentifierType) -> NSDiffableDataSourceSectionSnapshot<ItemIdentifierType> {
        if let snapshot = sectionSnapshots[section] { return snapshot }
        var snapshot = NSDiffableDataSourceSectionSnapshot<ItemIdentifierType>()
        snapshot.append(current.itemIdentifiers(inSection: section))
        return snapshot
    }

    public func apply(
        _ snapshot: NSDiffableDataSourceSectionSnapshot<ItemIdentifierType>,
        to section: SectionIdentifierType,
        animatingDifferences: Bool = true,
        completion: (() -> Void)? = nil
    ) {
        var next = current
        next.replaceItems(snapshot.visibleItems, in: section)
        var trees = sectionSnapshots
        trees[section] = snapshot
        update(next, sectionSnapshots: trees, completion: completion)
    }

    public func apply(
        _ snapshot: NSDiffableDataSourceSectionSnapshot<ItemIdentifierType>,
        to section: SectionIdentifierType,
        animatingDifferences: Bool = true
    ) async {
        apply(snapshot, to: section, animatingDifferences: animatingDifferences, completion: nil)
    }

    private func update(
        _ snapshot: NSDiffableDataSourceSnapshot<SectionIdentifierType, ItemIdentifierType>,
        sectionSnapshots: [SectionIdentifierType: NSDiffableDataSourceSectionSnapshot<ItemIdentifierType>],
        completion: (() -> Void)?
    ) {
        if !sectionSnapshots.isEmpty {
            var identifiers = Set<ItemIdentifierType>()
            for section in snapshot.sectionIdentifiers {
                for item in sectionSnapshots[section]?.items ?? snapshot.itemIdentifiers(inSection: section) {
                    precondition(identifiers.insert(item).inserted, "Item identifiers must be unique across all sections.")
                }
            }
        }

        let selection = collectionView?.indexPathsForSelectedItems?.first.flatMap { current.itemIdentifier(at: $0) }
        current = snapshot
        self.sectionSnapshots = sectionSnapshots
        if let collectionView, collectionView.dataSource === self {
            collectionView.reloadData()
            collectionView.layoutIfNeeded()
            if let selection, let path = snapshot.indexPath(for: selection) {
                collectionView.selectItem(at: path, animated: false, scrollPosition: [])
            }
        }
        completion?()
    }

    open func apply(
        _ snapshot: NSDiffableDataSourceSnapshot<SectionIdentifierType, ItemIdentifierType>,
        animatingDifferences: Bool = true
    ) async {
        apply(snapshot, animatingDifferences: animatingDifferences, completion: nil)
    }

    open func applySnapshotUsingReloadData(
        _ snapshot: NSDiffableDataSourceSnapshot<SectionIdentifierType, ItemIdentifierType>,
        completion: (() -> Void)? = nil
    ) {
        apply(snapshot, animatingDifferences: false, completion: completion)
    }

    open func applySnapshotUsingReloadData(_ snapshot: NSDiffableDataSourceSnapshot<SectionIdentifierType, ItemIdentifierType>) async {
        apply(snapshot, animatingDifferences: false, completion: nil)
    }

    open func numberOfSections(in collectionView: UICollectionView) -> Int { current.numberOfSections }

    open func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        current.itemCount(at: section)
    }

    open func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind elementKind: String,
                             at indexPath: IndexPath) -> UICollectionReusableView {
        guard let view = supplementaryViewProvider?(collectionView, elementKind, indexPath) else {
            preconditionFailure("Provide a UICollectionReusableView for \(elementKind) at \(indexPath).")
        }
        return view
    }

    open func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        guard let identifier = itemIdentifier(for: indexPath),
              let cell = cellProvider(collectionView, indexPath, identifier) else {
            preconditionFailure("The cell provider must return a cell for every item in the snapshot.")
        }
        return cell
    }
}
#endif
