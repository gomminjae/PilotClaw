#if os(WASI)
import Foundation
import PilotClawRuntime

// Deletes, reloads and move sources refer to the original data. Inserts and move
// destinations refer to the final data, regardless of the order of API calls.
struct ListUpdateMapping {
    let section: (Int) -> Int?
    let item: (IndexPath) -> IndexPath?
    var reloadedSections: Set<Int> = []
    var reloadedItems: Set<IndexPath> = []
    var reconfiguredItems: Set<IndexPath> = []

    var reconfiguredDestinations: [IndexPath] {
        reconfiguredItems.compactMap(retainedItem).sorted()
    }

    func retainedSection(_ index: Int) -> Int? {
        reloadedSections.contains(index) ? nil : section(index)
    }

    func retainedItem(_ path: IndexPath) -> IndexPath? {
        guard !reloadedSections.contains(path.section), !reloadedItems.contains(path) else { return nil }
        return item(path)
    }
}

struct ListChanges<Index: Hashable> {
    enum Operation {
        case insert([Index]), delete([Index]), reload([Index]), reconfigure([Index]), move(Index, Index)

        var isEmpty: Bool {
            switch self {
            case .insert(let indices), .delete(let indices), .reload(let indices), .reconfigure(let indices): indices.isEmpty
            case .move: false
            }
        }
    }

    var inserted: Set<Index> = []
    var deleted: Set<Index> = []
    var reloaded: Set<Index> = []
    var reconfigured: Set<Index> = []
    var moved: [Index: Index] = [:]
    var valid = true

    mutating func add(_ operation: Operation) {
        switch operation {
        case .insert(let indices):
            for index in indices where !inserted.insert(index).inserted { valid = false }
        case .delete(let indices):
            for index in indices where !deleted.insert(index).inserted { valid = false }
        case .reload(let indices):
            for index in indices where !reloaded.insert(index).inserted { valid = false }
        case .reconfigure(let indices):
            reconfigured.formUnion(indices)
        case .move(let source, let destination):
            if moved.updateValue(destination, forKey: source) != nil { valid = false }
        }
    }
}

@MainActor
struct ListBatch {
    typealias Completion = (Bool) -> Void

    private(set) var depth = 0
    private var pending: Updates?

    mutating func begin(counts: [Int], revision: UInt) {
        if depth == 0 { pending = Updates(counts: counts, revision: revision) }
        depth += 1
    }

    mutating func end(completion: Completion?) -> Updates? {
        guard depth > 0 else { return nil }
        if let completion { pending?.completions.append(completion) }
        depth -= 1
        guard depth == 0 else { return nil }
        defer { pending = nil }
        return pending
    }

    mutating func changeSections(_ operation: ListChanges<Int>.Operation, animated: Bool) {
        pending?.sections.add(operation)
        if animated && !operation.isEmpty { pending?.animated = true }
    }

    mutating func changeItems(_ operation: ListChanges<IndexPath>.Operation, animated: Bool) {
        pending?.items.add(operation)
        if animated && !operation.isEmpty { pending?.animated = true }
    }

    struct Updates {
        let counts: [Int]
        let revision: UInt
        var sections = ListChanges<Int>()
        var items = ListChanges<IndexPath>()
        var animated = false
        var completions: [Completion] = []

        var isEmpty: Bool {
            sections.inserted.isEmpty && sections.deleted.isEmpty && sections.reloaded.isEmpty && sections.moved.isEmpty &&
                items.inserted.isEmpty && items.deleted.isEmpty && items.reloaded.isEmpty && items.reconfigured.isEmpty &&
                items.moved.isEmpty
        }

        func mapping(to next: [Int]) -> ListUpdateMapping? {
            guard let sectionMap = IndexMapping(sections, before: counts.count, after: next.count),
                  items.valid else { return nil }

            func validSource(_ path: IndexPath) -> Bool {
                path.count == 2 && counts.indices.contains(path.section) &&
                    (0..<counts[path.section]).contains(path.item) &&
                    sectionMap.destination(of: path.section) != nil && !sections.reloaded.contains(path.section)
            }
            let reloadedDestinations = Set(sections.reloaded.compactMap(sectionMap.destination))
            func validDestination(_ path: IndexPath) -> Bool {
                path.count == 2 && next.indices.contains(path.section) &&
                    (0..<next[path.section]).contains(path.item) &&
                    !sections.inserted.contains(path.section) && !reloadedDestinations.contains(path.section)
            }

            let sources = Set(items.moved.keys)
            let destinations = Set(items.moved.values)
            guard items.deleted.allSatisfy(validSource), items.reloaded.allSatisfy(validSource),
                  items.reconfigured.allSatisfy(validSource), items.reconfigured.isDisjoint(with: items.deleted),
                  sources.allSatisfy(validSource), items.inserted.allSatisfy(validDestination),
                  destinations.allSatisfy(validDestination), destinations.count == items.moved.count,
                  items.deleted.isDisjoint(with: items.reloaded), items.deleted.isDisjoint(with: sources),
                  items.reloaded.isDisjoint(with: sources), items.inserted.isDisjoint(with: destinations) else { return nil }

            // Account for moves separately at either end, including cross-section moves.
            let removed = Dictionary(grouping: items.deleted.union(sources), by: \.section)
            let added = Dictionary(grouping: items.inserted.union(destinations), by: \.section)
            var rowMaps: [Int: IndexMapping] = [:]
            for (index, count) in counts.enumerated() {
                guard let target = sectionMap.destination(of: index), !sections.reloaded.contains(index) else { continue }
                var changes = ListChanges<Int>()
                changes.deleted = Set((removed[index] ?? []).map(\.item))
                changes.inserted = Set((added[target] ?? []).map(\.item))
                guard let map = IndexMapping(changes, before: count, after: next[target]) else { return nil }
                rowMaps[index] = map
            }

            return ListUpdateMapping(section: sectionMap.destination, item: { path in
                if let moved = items.moved[path] { return moved }
                guard let section = sectionMap.destination(of: path.section) else { return nil }
                if sections.reloaded.contains(path.section) {
                    return (0..<next[section]).contains(path.item) ? IndexPath(item: path.item, section: section) : nil
                }
                return rowMaps[path.section]?.destination(of: path.item).map { IndexPath(item: $0, section: section) }
            }, reloadedSections: sections.reloaded, reloadedItems: items.reloaded,
               reconfiguredItems: items.reconfigured)
        }
    }
}

// Match the remaining indices in order after taking explicit operations out of
// both coordinate spaces. Only changed indices are stored, even for long lists.
private struct IndexMapping {
    let removed: IndexSet
    let added: IndexSet
    let moved: [Int: Int]

    init?(_ changes: ListChanges<Int>, before: Int, after: Int) {
        let sources = Set(changes.moved.keys)
        let destinations = Set(changes.moved.values)
        let removed = changes.deleted.union(sources)
        let added = changes.inserted.union(destinations)
        guard changes.valid, changes.deleted.isDisjoint(with: sources),
              changes.inserted.isDisjoint(with: destinations), destinations.count == changes.moved.count,
              changes.reloaded.isDisjoint(with: removed), before - removed.count == after - added.count,
              removed.allSatisfy((0..<before).contains), changes.reloaded.allSatisfy((0..<before).contains),
              added.allSatisfy((0..<after).contains) else { return nil }
        self.removed = IndexSet(removed)
        self.added = IndexSet(added)
        self.moved = changes.moved
    }

    func destination(of source: Int) -> Int? {
        if let destination = moved[source] { return destination }
        guard !removed.contains(source) else { return nil }
        var destination = source - removed.count(in: 0..<source)
        for range in added.rangeView {
            guard range.lowerBound <= destination else { break }
            destination += range.count
        }
        return destination
    }
}

func remapListEntries<Key: Hashable, Value>(_ entries: [Key: Value], by destination: (Key) -> Key?) -> [Key: Value] {
    Dictionary(uniqueKeysWithValues: entries.compactMap { key, value in destination(key).map { ($0, value) } })
}

@MainActor
final class ListUpdateMotion {
    private lazy var id = Preview.allocateViewID()
    private var revision: UInt32 = 0
    private var animation: AnimationSpec?
    private var hasRendered = false

    func start(animated: Bool) -> Bool {
        revision &+= 1
        let enabled = animated && hasRendered && !PreviewPreferences.reduceMotion
        animation = enabled ? AnimationSpec(curve: .easeInOut, duration: 0.3) : nil
        return enabled
    }

    func scope(_ child: Element) -> Element {
        hasRendered = true
        return .animationScope(id: id, revision: revision, animation: animation, child: child)
    }

    func complete(_ completions: [ListBatch.Completion], finished: Bool, animated: Bool) {
        guard !completions.isEmpty else { return }
        let started = revision
        Self.complete(animated: animated) {
            let finished = finished && self.revision == started
            for completion in completions { completion(finished) }
        }
    }

    static func complete(animated: Bool, _ completion: (() -> Void)?) {
        guard let completion else { return }
        if animated {
            Preview.afterMotion(completion)
        } else {
            completion()
        }
    }
}
#endif
