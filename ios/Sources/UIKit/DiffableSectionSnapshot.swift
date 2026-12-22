#if os(WASI)
import Foundation

public struct NSDiffableDataSourceSectionSnapshot<ItemIdentifierType: Hashable & Sendable>: Sendable {
    private struct Node: Sendable {
        var parent: ItemIdentifierType?
        var children: [ItemIdentifierType] = []
    }

    public private(set) var rootItems: [ItemIdentifierType] = []
    private var nodes: [ItemIdentifierType: Node] = [:]
    private var expanded: Set<ItemIdentifierType> = []

    public init() {}

    public init(_ snapshot: Self) { self = snapshot }

    public var items: [ItemIdentifierType] { descendants(of: rootItems) }

    public var visibleItems: [ItemIdentifierType] { descendants(of: rootItems, visibleOnly: true) }

    public var expandedItems: [ItemIdentifierType] { items.filter(expanded.contains) }

    public mutating func append(_ items: [ItemIdentifierType], to parent: ItemIdentifierType? = nil) {
        var snapshot = Self()
        precondition(Set(items).count == items.count, "Section snapshot item identifiers must be unique.")
        snapshot.rootItems = items
        for item in items { snapshot.nodes[item] = Node(parent: nil) }
        attach(snapshot, to: parent, at: children(of: parent).count)
    }

    public mutating func insert(_ items: [ItemIdentifierType], before item: ItemIdentifierType) {
        var snapshot = Self()
        snapshot.append(items)
        insert(snapshot, before: item)
    }

    public mutating func insert(_ items: [ItemIdentifierType], after item: ItemIdentifierType) {
        var snapshot = Self()
        snapshot.append(items)
        insert(snapshot, after: item)
    }

    public mutating func insert(_ snapshot: Self, before item: ItemIdentifierType) {
        insert(snapshot, nextTo: item, after: false)
    }

    public mutating func insert(_ snapshot: Self, after item: ItemIdentifierType) {
        insert(snapshot, nextTo: item, after: true)
    }

    public mutating func delete(_ items: [ItemIdentifierType]) {
        for item in items {
            guard let node = nodes[item] else { continue }
            let subtree = descendants(of: [item])
            setChildren(children(of: node.parent).filter { $0 != item }, of: node.parent)
            for descendant in subtree {
                nodes.removeValue(forKey: descendant)
                expanded.remove(descendant)
            }
        }
    }

    public mutating func deleteAll() { self = Self() }

    public mutating func replace(childrenOf parent: ItemIdentifierType, using snapshot: Self) {
        delete(children(of: parent))
        attach(snapshot, to: parent, at: 0)
    }

    public mutating func expand(_ items: [ItemIdentifierType]) {
        expanded.formUnion(items.filter(contains))
    }

    public mutating func collapse(_ items: [ItemIdentifierType]) {
        expanded.subtract(items)
    }

    public func contains(_ item: ItemIdentifierType) -> Bool { nodes[item] != nil }

    public func index(of item: ItemIdentifierType) -> Int? { items.firstIndex(of: item) }

    public func parent(of child: ItemIdentifierType) -> ItemIdentifierType? { nodes[child]?.parent }

    public func level(of item: ItemIdentifierType) -> Int {
        guard contains(item) else { return NSNotFound }
        var level = 0
        var ancestor = parent(of: item)
        while let current = ancestor {
            level += 1
            ancestor = parent(of: current)
        }
        return level
    }

    public func isExpanded(_ item: ItemIdentifierType) -> Bool {
        precondition(contains(item), "The item must exist in the section snapshot.")
        return expanded.contains(item)
    }

    public func isVisible(_ item: ItemIdentifierType) -> Bool {
        precondition(contains(item), "The item must exist in the section snapshot.")
        var ancestor = parent(of: item)
        while let current = ancestor {
            if !expanded.contains(current) { return false }
            ancestor = parent(of: current)
        }
        return true
    }

    public func snapshot(of parent: ItemIdentifierType, includingParent: Bool = false) -> Self {
        var result = Self()
        result.rootItems = includingParent ? [parent] : children(of: parent)
        for item in descendants(of: result.rootItems) {
            result.nodes[item] = nodes[item]
            if expanded.contains(item) { result.expanded.insert(item) }
        }
        for root in result.rootItems { result.nodes[root]?.parent = nil }
        return result
    }

    public func visualDescription() -> String {
        let visible = Set(visibleItems)
        let lines = items.map { item in
            let indent = String(repeating: "  ", count: level(of: item))
            let expansion = expanded.contains(item) ? "+" : "-"
            let visibility = visible.contains(item) ? "*" : " "
            return "\(indent)\(expansion)\(visibility)\(item)"
        }
        return (["<NSDiffableDataSourceSectionSnapshot"] + lines + [">"]).joined(separator: "\n")
    }

    private func descendants(of roots: [ItemIdentifierType], visibleOnly: Bool = false) -> [ItemIdentifierType] {
        var pending = Array(roots.reversed())
        var result: [ItemIdentifierType] = []
        while let item = pending.popLast() {
            result.append(item)
            if !visibleOnly || expanded.contains(item) {
                pending.append(contentsOf: children(of: item).reversed())
            }
        }
        return result
    }

    private func children(of parent: ItemIdentifierType?) -> [ItemIdentifierType] {
        guard let parent else { return rootItems }
        guard let node = nodes[parent] else { preconditionFailure("The parent must exist in the section snapshot.") }
        return node.children
    }

    private mutating func setChildren(_ children: [ItemIdentifierType], of parent: ItemIdentifierType?) {
        if let parent { nodes[parent]?.children = children }
        else { rootItems = children }
    }

    private mutating func insert(_ snapshot: Self, nextTo item: ItemIdentifierType, after: Bool) {
        guard let node = nodes[item], let index = children(of: node.parent).firstIndex(of: item) else {
            preconditionFailure("Insert relative to an item in the section snapshot.")
        }
        attach(snapshot, to: node.parent, at: index + (after ? 1 : 0))
    }

    private mutating func attach(_ snapshot: Self, to parent: ItemIdentifierType?, at index: Int) {
        precondition(snapshot.nodes.keys.allSatisfy { nodes[$0] == nil },
                     "Section snapshot item identifiers must be unique.")
        var siblings = children(of: parent)
        siblings.insert(contentsOf: snapshot.rootItems, at: index)
        setChildren(siblings, of: parent)
        for (item, node) in snapshot.nodes { nodes[item] = node }
        for root in snapshot.rootItems { nodes[root]?.parent = parent }
        expanded.formUnion(snapshot.expanded)
    }
}
#endif
