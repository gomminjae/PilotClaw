#if os(WASI)
import Foundation

@MainActor
public protocol NSCollectionLayoutContainer: AnyObject {
    var contentSize: CGSize { get }
    var effectiveContentSize: CGSize { get }
    var contentInsets: NSDirectionalEdgeInsets { get }
    var effectiveContentInsets: NSDirectionalEdgeInsets { get }
}

@MainActor
public protocol NSCollectionLayoutEnvironment: AnyObject {
    var container: any NSCollectionLayoutContainer { get }
    var traitCollection: UITraitCollection { get }
}

@MainActor
private final class PreviewCollectionContainer: NSCollectionLayoutContainer {
    let contentSize: CGSize
    var effectiveContentSize: CGSize { contentSize }
    var contentInsets: NSDirectionalEdgeInsets { .zero }
    var effectiveContentInsets: NSDirectionalEdgeInsets { .zero }

    init(size: CGSize) { contentSize = size }
}

@MainActor
private final class PreviewCollectionEnvironment: NSCollectionLayoutEnvironment {
    let container: any NSCollectionLayoutContainer
    let traitCollection: UITraitCollection

    init(size: CGSize, traits: UITraitCollection) {
        container = PreviewCollectionContainer(size: size)
        traitCollection = traits
    }
}

public final class NSCollectionLayoutDimension: NSObject {
    private enum Kind { case width, height, absolute, estimated }
    private let kind: Kind
    public let dimension: CGFloat
    public var isFractionalWidth: Bool { kind == .width }
    public var isFractionalHeight: Bool { kind == .height }
    public var isAbsolute: Bool { kind == .absolute }
    public var isEstimated: Bool { kind == .estimated }

    private init(_ kind: Kind, _ dimension: CGFloat) {
        self.kind = kind
        self.dimension = dimension
    }

    public static func fractionalWidth(_ value: CGFloat) -> NSCollectionLayoutDimension { .init(.width, value) }
    public static func fractionalHeight(_ value: CGFloat) -> NSCollectionLayoutDimension { .init(.height, value) }
    public static func absolute(_ value: CGFloat) -> NSCollectionLayoutDimension { .init(.absolute, value) }
    public static func estimated(_ value: CGFloat) -> NSCollectionLayoutDimension { .init(.estimated, value) }

    fileprivate func resolve(in size: CGSize) -> CGFloat {
        let value: CGFloat = switch kind {
        case .width: size.width * dimension
        case .height: size.height * dimension
        case .absolute, .estimated: dimension
        }
        return value.isFinite ? max(0, value) : 0
    }
}

public final class NSCollectionLayoutSize: NSObject {
    public let widthDimension: NSCollectionLayoutDimension
    public let heightDimension: NSCollectionLayoutDimension

    public init(widthDimension: NSCollectionLayoutDimension, heightDimension: NSCollectionLayoutDimension) {
        self.widthDimension = widthDimension
        self.heightDimension = heightDimension
    }

    func resolve(in size: CGSize) -> CGSize {
        CGSize(width: widthDimension.resolve(in: size), height: heightDimension.resolve(in: size))
    }
}

public final class NSCollectionLayoutSpacing: NSObject {
    public let spacing: CGFloat
    public let isFlexibleSpacing: Bool
    public var isFixedSpacing: Bool { !isFlexibleSpacing }

    private init(_ spacing: CGFloat, flexible: Bool) {
        self.spacing = spacing.isFinite ? max(0, spacing) : 0
        isFlexibleSpacing = flexible
    }

    public static func fixed(_ value: CGFloat) -> NSCollectionLayoutSpacing { .init(value, flexible: false) }
    public static func flexible(_ value: CGFloat) -> NSCollectionLayoutSpacing { .init(value, flexible: true) }
}

@MainActor
open class NSCollectionLayoutItem: NSObject {
    public let layoutSize: NSCollectionLayoutSize
    public let supplementaryItems: [NSCollectionLayoutSupplementaryItem]
    open var contentInsets: NSDirectionalEdgeInsets = .zero

    public init(layoutSize: NSCollectionLayoutSize) {
        self.layoutSize = layoutSize
        supplementaryItems = []
    }

    public init(layoutSize: NSCollectionLayoutSize, supplementaryItems: [NSCollectionLayoutSupplementaryItem]) {
        self.layoutSize = layoutSize
        self.supplementaryItems = supplementaryItems
    }

    fileprivate func contentFrame(in frame: CGRect) -> CGRect {
        var insets = contentInsets
        if layoutSize.widthDimension.isEstimated {
            insets.leading = 0
            insets.trailing = 0
        }
        if layoutSize.heightDimension.isEstimated {
            insets.top = 0
            insets.bottom = 0
        }
        return insets.inset(frame)
    }
}

@MainActor
open class NSCollectionLayoutGroup: NSCollectionLayoutItem {
    public let subitems: [NSCollectionLayoutItem]
    open var interItemSpacing: NSCollectionLayoutSpacing?
    fileprivate let axis: UICollectionViewFlowLayout.ScrollDirection
    fileprivate let repeatCount: Int?

    private init(layoutSize: NSCollectionLayoutSize, subitems: [NSCollectionLayoutItem],
                 axis: UICollectionViewFlowLayout.ScrollDirection, repeatCount: Int? = nil) {
        self.axis = axis
        self.subitems = subitems
        self.repeatCount = repeatCount
        super.init(layoutSize: layoutSize)
    }

    public static func horizontal(layoutSize: NSCollectionLayoutSize, subitems: [NSCollectionLayoutItem]) -> NSCollectionLayoutGroup {
        .init(layoutSize: layoutSize, subitems: subitems, axis: .horizontal)
    }

    public static func vertical(layoutSize: NSCollectionLayoutSize, subitems: [NSCollectionLayoutItem]) -> NSCollectionLayoutGroup {
        .init(layoutSize: layoutSize, subitems: subitems, axis: .vertical)
    }

    public static func horizontal(layoutSize: NSCollectionLayoutSize, repeatingSubitem: NSCollectionLayoutItem,
                                  count: Int) -> NSCollectionLayoutGroup {
        .init(layoutSize: layoutSize, subitems: [repeatingSubitem], axis: .horizontal, repeatCount: count)
    }

    public static func vertical(layoutSize: NSCollectionLayoutSize, repeatingSubitem: NSCollectionLayoutItem,
                                count: Int) -> NSCollectionLayoutGroup {
        .init(layoutSize: layoutSize, subitems: [repeatingSubitem], axis: .vertical, repeatCount: count)
    }

    public static func horizontal(layoutSize: NSCollectionLayoutSize, subitem: NSCollectionLayoutItem,
                                  count: Int) -> NSCollectionLayoutGroup {
        horizontal(layoutSize: layoutSize, repeatingSubitem: subitem, count: count)
    }

    public static func vertical(layoutSize: NSCollectionLayoutSize, subitem: NSCollectionLayoutItem,
                                count: Int) -> NSCollectionLayoutGroup {
        vertical(layoutSize: layoutSize, repeatingSubitem: subitem, count: count)
    }

    fileprivate func itemFrames(in frame: CGRect, limit: Int, depth: Int = 0) -> [CollectionItemTemplate] {
        guard limit > 0, depth < 64, !subitems.isEmpty else { return [] }
        let bounds = contentFrame(in: frame)
        let available = axis.primary(bounds.size)
        let gap = interItemSpacing?.spacing ?? 0
        let itemSizes = subitems.map { $0.layoutSize.resolve(in: bounds.size) }
        let count: Int
        if let repeatCount {
            count = max(0, repeatCount)
        } else if itemSizes.count == 1, let size = itemSizes.first {
            let stride = axis.primary(size) + gap
            let fitting = stride > 0 ? ((available + gap) / stride).rounded(.down) : 0
            count = max(1, Int(exactly: fitting) ?? limit)
        } else {
            count = subitems.count
        }
        guard count > 0 else { return [] }

        let occupied = if repeatCount != nil {
            available
        } else if itemSizes.count == 1, let size = itemSizes.first {
            axis.primary(size) * CGFloat(count)
        } else {
            itemSizes.reduce(CGFloat(0)) { $0 + axis.primary($1) }
        }
        let spacing = interItemSpacing?.isFlexibleSpacing == true && count > 1
            ? max(gap, (available - occupied) / CGFloat(count - 1)) : gap
        let equalLength = max(0, (available - CGFloat(count - 1) * spacing) / CGFloat(count))
        var cursor: CGFloat = 0
        var frames: [CollectionItemTemplate] = []
        let slots = subitems.count == 1 ? min(count, limit) : count
        for index in 0..<slots {
            let subitemIndex = subitems.count == 1 ? 0 : index
            let item = subitems[subitemIndex]
            let size = itemSizes[subitemIndex]
            let length = repeatCount == nil ? axis.primary(size) : equalLength
            let origin = axis.point(primary: cursor, cross: 0)
            let childSize = axis.size(primary: length, cross: axis.cross(size))
            let child = CGRect(origin: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
                               size: childSize)
            if let group = item as? NSCollectionLayoutGroup {
                frames += group.itemFrames(in: child, limit: limit - frames.count, depth: depth + 1)
            } else {
                frames.append(.init(frame: item.contentFrame(in: child),
                                    supplementary: item.supplementaryItems.map { CollectionItemSupplementary($0) }))
            }
            if frames.count >= limit { break }
            cursor += length + spacing
        }
        return frames
    }
}

public enum NSRectAlignment: Int, Sendable {
    case none, top, topLeading, leading, bottomLeading, bottom, bottomTrailing, trailing, topTrailing
}

@MainActor
open class NSCollectionLayoutSupplementaryItem: NSCollectionLayoutItem {
    public let elementKind: String
    public let containerAnchor: NSCollectionLayoutAnchor
    public let itemAnchor: NSCollectionLayoutAnchor?
    open var zIndex = 0

    public convenience init(layoutSize: NSCollectionLayoutSize, elementKind: String,
                            containerAnchor: NSCollectionLayoutAnchor) {
        self.init(layoutSize: layoutSize, elementKind: elementKind, containerAnchor: containerAnchor, itemAnchor: nil)
    }

    public init(layoutSize: NSCollectionLayoutSize, elementKind: String, containerAnchor: NSCollectionLayoutAnchor,
                itemAnchor: NSCollectionLayoutAnchor?) {
        self.elementKind = elementKind
        self.containerAnchor = containerAnchor
        self.itemAnchor = itemAnchor
        super.init(layoutSize: layoutSize)
    }
}

@MainActor
open class NSCollectionLayoutBoundarySupplementaryItem: NSCollectionLayoutSupplementaryItem {
    public let alignment: NSRectAlignment
    public let offset: CGPoint
    open var extendsBoundary = true
    open var pinToVisibleBounds = false

    public convenience init(layoutSize: NSCollectionLayoutSize, elementKind: String, alignment: NSRectAlignment) {
        self.init(layoutSize: layoutSize, elementKind: elementKind, alignment: alignment, absoluteOffset: .zero)
    }

    public init(layoutSize: NSCollectionLayoutSize, elementKind: String, alignment: NSRectAlignment,
                absoluteOffset: CGPoint) {
        self.alignment = alignment
        offset = absoluteOffset
        super.init(layoutSize: layoutSize, elementKind: elementKind,
                   containerAnchor: NSCollectionLayoutAnchor(edges: alignment.anchorEdges), itemAnchor: nil)
    }
}

public enum UICollectionLayoutSectionOrthogonalScrollingBehavior: Int, Sendable {
    case none, continuous, continuousGroupLeadingBoundary, paging, groupPaging, groupPagingCentered
}

@MainActor
open class NSCollectionLayoutSection: NSObject {
    public let group: NSCollectionLayoutGroup
    open var contentInsets: NSDirectionalEdgeInsets = .zero
    open var interGroupSpacing: CGFloat = 0
    open var orthogonalScrollingBehavior: UICollectionLayoutSectionOrthogonalScrollingBehavior = .none
    open var boundarySupplementaryItems: [NSCollectionLayoutBoundarySupplementaryItem] = []
    var listConfiguration: UICollectionLayoutListConfiguration?

    public init(group: NSCollectionLayoutGroup) { self.group = group }
}

@MainActor
open class UICollectionViewCompositionalLayoutConfiguration: NSObject {
    open var scrollDirection: UICollectionViewFlowLayout.ScrollDirection = .vertical
    open var interSectionSpacing: CGFloat = 0
    open var boundarySupplementaryItems: [NSCollectionLayoutBoundarySupplementaryItem] = []
}

open class UICollectionViewCompositionalLayout: UICollectionViewLayout {
    public typealias SectionProvider = (Int, any NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection?

    open var configuration: UICollectionViewCompositionalLayoutConfiguration {
        didSet { invalidateLayout() }
    }

    private let provider: SectionProvider
    var listBackgroundColor: UIColor?
    private struct Key: Equatable {
        let counts: [Int]
        let viewport: CGSize
        let traits: UITraitCollection
        let axis: UICollectionViewFlowLayout.ScrollDirection
        let spacing: CGFloat
        let heights: [IndexPath: CGFloat]
        let globalBoundaries: [CompositionalBoundary]
        let supplementarySizes: [CollectionSupplementaryKey: CGSize]
    }
    private var cache: (Key, CompositionalGeometry)?

    public convenience init(section: NSCollectionLayoutSection) {
        self.init(section: section, configuration: .init())
    }

    public convenience init(section: NSCollectionLayoutSection, configuration: UICollectionViewCompositionalLayoutConfiguration) {
        self.init(sectionProvider: { _, _ in section }, configuration: configuration)
    }

    public convenience init(sectionProvider: @escaping SectionProvider) {
        self.init(sectionProvider: sectionProvider, configuration: .init())
    }

    public init(sectionProvider: @escaping SectionProvider, configuration: UICollectionViewCompositionalLayoutConfiguration) {
        self.provider = sectionProvider
        self.configuration = configuration
        super.init()
    }

    open override func invalidateLayout() {
        cache = nil
        super.invalidateLayout()
    }

    func geometry(counts: [Int], viewport: CGSize, heights: [IndexPath: CGFloat],
                  supplementarySizes: [CollectionSupplementaryKey: CGSize]) -> any CollectionLayoutGeometry {
        let traits = UITraitCollection(previewSize: viewport)
        let spacing = configuration.interSectionSpacing
        let axis = configuration.scrollDirection
        let path = IndexPath(item: 0, section: 0)
        let global = CompositionalBoundary.make(configuration.boundarySupplementaryItems, path: path, axis: axis,
                                               container: CGRect(origin: .zero, size: viewport), sizes: supplementarySizes)
        let key = Key(counts: counts, viewport: viewport, traits: traits,
                      axis: axis, spacing: spacing.isFinite ? max(0, spacing) : 0,
                      heights: heights, globalBoundaries: global, supplementarySizes: supplementarySizes)
        if let cache, key == cache.0 { return cache.1 }
        let environment = PreviewCollectionEnvironment(size: viewport, traits: traits)
        let result = CompositionalGeometry(counts: counts, viewport: viewport, axis: key.axis,
                                           spacing: key.spacing, heights: heights,
                                           globalBoundaries: global, supplementarySizes: supplementarySizes,
                                           section: { provider($0, environment) })
        cache = (key, result)
        return result
    }
}

private struct CompositionalGeometry: CollectionLayoutGeometry {
    private struct Section {
        let count: Int
        let start: CGFloat
        let end: CGFloat
        let extents: LayoutExtents
        let frames: [CGRect]
        let estimatedSlots: Set<Int>
        let supplementarySlots: [[CollectionItemSupplementary]]
        let orthogonal: OrthogonalCollectionSection?
        let listConfiguration: UICollectionLayoutListConfiguration?
    }

    let axis: UICollectionViewFlowLayout.ScrollDirection
    let contentSize: CGSize
    let supplementary: [CollectionSupplementaryLayout]
    let listSectionBackgrounds: [Int: ListSectionBackground]
    private let sections: [Section?]
    private let heights: [IndexPath: CGFloat]
    private let supplementaryBleed: CGSize?

    var hasEstimatedHeights: Bool { sections.contains { $0?.estimatedSlots.isEmpty == false } }

    func estimatesHeight(at path: IndexPath) -> Bool {
        guard path.count == 2, sections.indices.contains(path.section), let section = sections[path.section] else {
            return false
        }
        return section.estimatedSlots.contains(path.item % section.frames.count)
    }

    func listRow(at path: IndexPath) -> CollectionListRow? {
        guard let section = sections[path.section], let configuration = section.listConfiguration else { return nil }
        return CollectionListRow(showsSeparator: configuration.showsSeparators && path.item < section.count - 1,
                                 configuration: configuration)
    }

    @MainActor
    init(counts: [Int], viewport: CGSize, axis: UICollectionViewFlowLayout.ScrollDirection, spacing: CGFloat,
         heights: [IndexPath: CGFloat], globalBoundaries: [CompositionalBoundary],
         supplementarySizes: [CollectionSupplementaryKey: CGSize], section: (Int) -> NSCollectionLayoutSection?) {
        self.axis = axis
        self.heights = heights
        let bySection = Dictionary(grouping: heights.keys, by: \.section)
        let globalStart = globalBoundaries.lazy.filter(\.isLeading).map(\.reservedLength).max() ?? 0
        let globalFooter = globalBoundaries.lazy.filter { !$0.isLeading }.map(\.reservedLength).max() ?? 0
        let globalKeys = Set(globalBoundaries.map(\.key))
        var cursor = globalStart
        var hasSections = false
        var sections: [Section?] = []
        var itemSupplementaryBleed: CGSize?
        var supplementary: [CollectionSupplementaryLayout] = []
        var listBackgrounds: [Int: ListSectionBackground] = [:]
        for (index, count) in counts.enumerated() {
            guard let layout = section(index) else {
                sections.append(nil)
                continue
            }
            let container = layout.contentInsets.inset(CGRect(origin: .zero, size: viewport))
            let path = IndexPath(item: 0, section: index)
            let boundaries = CompositionalBoundary.make(layout.boundarySupplementaryItems, path: path, axis: axis,
                                                       container: container, sizes: supplementarySizes)
                .filter { !globalKeys.contains($0.key) }
            let leadingLength = boundaries.lazy.filter(\.isLeading).map(\.reservedLength).max() ?? 0
            let trailingLength = boundaries.lazy.filter { !$0.isLeading }.map(\.reservedLength).max() ?? 0
            guard count > 0 || !boundaries.isEmpty else {
                sections.append(nil)
                continue
            }
            let group = layout.group
            let size = group.layoutSize.resolve(in: container.size)
            let behavior = layout.orthogonalScrollingBehavior
            let groupAxis = behavior == .none ? axis : axis.perpendicular
            let length = groupAxis.primary(size)
            let gap = layout.interGroupSpacing.isFinite ? max(0, layout.interGroupSpacing) : 0
            let stride = length + gap
            guard size.width > 0, size.height > 0, stride.isFinite else {
                sections.append(nil)
                continue
            }
            let start = cursor + axis.primary(container.origin) + leadingLength
            let origin = behavior == .none ? axis.point(primary: 0, cross: axis.cross(container.origin)) : .zero
            let templates = group.itemFrames(in: CGRect(origin: origin, size: size), limit: count)
            let frames = templates.map(\.frame)
            let groups = frames.isEmpty ? 0 : (count - 1) / frames.count + 1
            guard groups > 0 || !boundaries.isEmpty else {
                sections.append(nil)
                continue
            }
            var estimatedSlots: Set<Int> = []
            if behavior == .none, axis == .vertical, group.layoutSize.heightDimension.isEstimated,
               group.axis == .horizontal || frames.count == 1,
               group.subitems.allSatisfy({ !($0 is NSCollectionLayoutGroup) }) {
                for slot in frames.indices {
                    let item = group.subitems[group.subitems.count == 1 ? 0 : slot]
                    if item.layoutSize.heightDimension.isEstimated { estimatedSlots.insert(slot) }
                }
            }
            var measuredGroups: [Int: CGFloat] = [:]
            if !estimatedSlots.isEmpty {
                let paths = (bySection[index] ?? []).filter { estimatedSlots.contains($0.item % frames.count) }
                for groupIndex in Set(paths.map { $0.item / frames.count }) {
                    let first = groupIndex * frames.count
                    var bottom: CGFloat = 0
                    for slot in 0..<min(frames.count, count - first) {
                        let path = IndexPath(item: first + slot, section: index)
                        let height = estimatedSlots.contains(slot) ? heights[path] ?? frames[slot].height : frames[slot].height
                        bottom = max(bottom, frames[slot].minY + height)
                    }
                    measuredGroups[groupIndex] = bottom + max(0, group.contentInsets.bottom) + gap
                }
            }
            let extents = LayoutExtents(count: groups, estimate: stride, measured: measuredGroups)
            let itemsLength = groups > 0 ? extents.offset(at: groups) - gap : 0
            let orthogonal = groups > 0 && behavior != .none ? OrthogonalCollectionSection(
                frame: CGRect(origin: axis.point(primary: start, cross: axis.cross(container.origin)),
                              size: axis.size(primary: axis.primary(size), cross: axis.cross(container.size))),
                axis: groupAxis, groupLength: length, stride: stride, itemsLength: itemsLength, behavior: behavior
            ) : nil
            let end = start + (orthogonal.map { axis.primary($0.frame.size) } ?? itemsLength)
            let endInset = axis == .vertical ? layout.contentInsets.bottom : layout.contentInsets.trailing
            let next = end + trailingLength + endInset + spacing
            guard next.isFinite, start.isFinite, end >= start else {
                sections.append(nil)
                continue
            }
            let list = axis == .vertical && orthogonal == nil ? layout.listConfiguration : nil
            if let list {
                listBackgrounds[index] = ListSectionBackground(
                    frame: CGRect(x: 0, y: cursor, width: viewport.width, height: end + trailingLength + endInset - cursor),
                    rows: CGRect(x: container.minX, y: start, width: container.width, height: itemsLength),
                    sectionColor: list.previewBackgroundColor,
                    rowColor: list.appearance == .plain ? nil : .secondarySystemGroupedBackground,
                    cornerRadius: list.appearance == .insetGrouped ? 10 : 0
                )
            }
            if groups > 0 {
                let measuredHeights = (bySection[index] ?? []).compactMap { heights[$0] }
                let measuredRange = measuredHeights.min().flatMap { minimum in measuredHeights.max().map { minimum...$0 } }
                for (slot, template) in templates.enumerated() where !template.supplementary.isEmpty {
                    let range = estimatedSlots.contains(slot) ? measuredRange : nil
                    let bleed = template.supplementaryBleed(measuredRange: range)
                    let previous = itemSupplementaryBleed ?? .zero
                    itemSupplementaryBleed = CGSize(width: max(previous.width, bleed.width),
                                                    height: max(previous.height, bleed.height))
                }
                sections.append(Section(count: count, start: start, end: end, extents: extents, frames: frames,
                                        estimatedSlots: estimatedSlots, supplementarySlots: templates.map(\.supplementary),
                                        orthogonal: orthogonal, listConfiguration: list))
            } else {
                sections.append(nil)
            }
            for boundary in boundaries {
                if let placed = boundary.place(itemsStart: start, itemsEnd: end, axis: axis) {
                    supplementary.append(placed)
                }
            }
            hasSections = true
            cursor = next
        }
        let contentEnd = hasSections ? max(globalStart, cursor - spacing) : globalStart
        for boundary in globalBoundaries {
            if let placed = boundary.place(itemsStart: globalStart, itemsEnd: contentEnd, axis: axis) {
                supplementary.append(placed)
            }
        }
        self.sections = sections
        self.supplementary = supplementary
        listSectionBackgrounds = listBackgrounds
        supplementaryBleed = itemSupplementaryBleed
        contentSize = axis.size(primary: contentEnd + globalFooter, cross: axis.cross(viewport))
    }

    func orthogonalSection(at index: Int) -> OrthogonalCollectionSection? {
        sections.indices.contains(index) ? sections[index]?.orthogonal : nil
    }

    func visibleOrthogonalSections(in bounds: CGRect) -> [Int] {
        sections.indices.filter { sections[$0]?.orthogonal?.frame.intersects(bounds) == true }
    }

    func frame(for path: IndexPath) -> CGRect? {
        guard path.count == 2, sections.indices.contains(path.section), let section = sections[path.section],
              (0..<section.count).contains(path.item) else { return nil }
        let frame = itemFrame(for: path, in: section)
        guard let viewport = section.orthogonal?.frame else { return frame }
        return frame.offsetBy(dx: viewport.minX, dy: viewport.minY)
    }

    private func itemFrame(for path: IndexPath, in section: Section) -> CGRect {
        let group = path.item / section.frames.count
        let slot = path.item % section.frames.count
        let itemAxis = section.orthogonal?.axis ?? axis
        let origin = section.orthogonal?.leadingPadding ?? section.start
        let offset = itemAxis.point(primary: origin + section.extents.offset(at: group), cross: 0)
        var frame = section.frames[slot].offsetBy(dx: offset.x, dy: offset.y)
        if section.estimatedSlots.contains(slot), let height = heights[path] { frame.size.height = height }
        return frame
    }

    func itemSupplementaryLayout(for key: CollectionSupplementaryKey) -> CollectionSupplementaryLayout? {
        guard let frame = frame(for: key.path), let section = sections[key.path.section] else { return nil }
        let templates = section.supplementarySlots[key.path.item % section.frames.count]
        return templates.first { $0.kind == key.kind }?.layout(relativeTo: frame, path: key.path)
    }

    func itemSupplementary(in bounds: CGRect) -> [CollectionSupplementaryLayout] {
        guard let bleed = supplementaryBleed, !bounds.isEmpty else { return [] }
        return itemSupplementary(for: visibleItems(in: bounds.insetBy(dx: -bleed.width, dy: -bleed.height)))
    }

    func orthogonalSupplementary(in bounds: CGRect, section: Int) -> [CollectionSupplementaryLayout] {
        guard let bleed = supplementaryBleed, !bounds.isEmpty else { return [] }
        return itemSupplementary(for: orthogonalItems(in: bounds.insetBy(dx: -bleed.width, dy: -bleed.height), section: section))
    }

    private func itemSupplementary(for items: [CollectionItemFrame]) -> [CollectionSupplementaryLayout] {
        items.flatMap { path, frame in
            guard let section = sections[path.section] else { return [CollectionSupplementaryLayout]() }
            return section.supplementarySlots[path.item % section.frames.count].compactMap {
                $0.layout(relativeTo: frame, path: path)
            }
        }
    }

    func visibleItems(in bounds: CGRect) -> [CollectionItemFrame] {
        guard !bounds.isEmpty else { return [] }
        let start = axis.primary(bounds.origin)
        let end = start + axis.primary(bounds.size)
        return sections.enumerated().flatMap { index, candidate -> [CollectionItemFrame] in
            guard let section = candidate, section.orthogonal == nil,
                  section.end > start, section.start < end else { return [] }
            return visibleItems(in: bounds, section: section, index: index, origin: section.start, axis: axis)
        }
    }

    func orthogonalItems(in bounds: CGRect, section index: Int) -> [CollectionItemFrame] {
        guard sections.indices.contains(index), let section = sections[index], let orthogonal = section.orthogonal,
              !bounds.isEmpty else { return [] }
        return visibleItems(in: bounds, section: section, index: index,
                            origin: orthogonal.leadingPadding, axis: orthogonal.axis)
    }

    private func visibleItems(in bounds: CGRect, section: Section, index: Int, origin: CGFloat,
                              axis: UICollectionViewFlowLayout.ScrollDirection) -> [CollectionItemFrame] {
        let start = axis.primary(bounds.origin)
        let end = start + axis.primary(bounds.size)
        var items: [CollectionItemFrame] = []
        for group in section.extents.intersecting(from: start - origin, to: end - origin) {
            let first = group * section.frames.count
            let count = min(section.frames.count, section.count - first)
            for item in first..<(first + count) {
                let path = IndexPath(item: item, section: index)
                let rect = itemFrame(for: path, in: section)
                if rect.intersects(bounds) { items.append((path, rect)) }
            }
        }
        return items
    }
}

private struct CompositionalBoundary: Equatable {
    let key: CollectionSupplementaryKey
    let isLeading: Bool
    let reservedLength: CGFloat
    let zIndex: Int
    let pins: Bool
    let size: CGSize
    let crossOrigin: CGFloat
    let primaryOffset: CGFloat
    let estimatedDimensions: CollectionFittingDimensions

    @MainActor
    static func make(_ items: [NSCollectionLayoutBoundarySupplementaryItem], path: IndexPath,
                     axis: UICollectionViewFlowLayout.ScrollDirection, container: CGRect,
                     sizes: [CollectionSupplementaryKey: CGSize]) -> [Self] {
        var kinds: Set<String> = []
        return items.compactMap {
            guard let boundary = Self(item: $0, path: path, axis: axis, container: container, sizes: sizes),
                  kinds.insert(boundary.key.kind).inserted else { return nil }
            return boundary
        }
    }

    @MainActor
    private init?(item: NSCollectionLayoutBoundarySupplementaryItem, path: IndexPath,
                  axis: UICollectionViewFlowLayout.ScrollDirection, container: CGRect,
                  sizes: [CollectionSupplementaryKey: CGSize]) {
        let align = item.alignment
        let primary: (leading: Bool, trailing: Bool)
        let cross: (leading: Bool, trailing: Bool)
        switch axis {
        case .vertical:
            primary = ([.top, .topLeading, .topTrailing].contains(align),
                       [.bottom, .bottomLeading, .bottomTrailing].contains(align))
            cross = ([.topLeading, .bottomLeading].contains(align),
                     [.topTrailing, .bottomTrailing].contains(align))
        case .horizontal:
            primary = ([.leading, .topLeading, .bottomLeading].contains(align),
                       [.trailing, .topTrailing, .bottomTrailing].contains(align))
            cross = ([.topLeading, .topTrailing].contains(align),
                     [.bottomLeading, .bottomTrailing].contains(align))
        }
        guard primary.leading || primary.trailing else { return nil }
        let key = CollectionSupplementaryKey(kind: item.elementKind, path: path)
        var size = item.layoutSize.resolve(in: container.size)
        var estimated: CollectionFittingDimensions = []
        if item.layoutSize.widthDimension.isEstimated {
            estimated.insert(.width)
            if let measured = sizes[key], measured.width > 0 { size.width = measured.width }
        }
        if item.layoutSize.heightDimension.isEstimated {
            estimated.insert(.height)
            if let measured = sizes[key], measured.height > 0 { size.height = measured.height }
        }
        let available = axis.cross(container.size) - axis.cross(size)
        let alignmentOffset = cross.leading ? 0 : (cross.trailing ? available : available / 2)
        let crossOrigin = axis.cross(container.origin) + alignmentOffset + axis.cross(item.offset)
        let primaryOffset = axis.primary(item.offset)
        guard size.width > 0, size.height > 0, crossOrigin.isFinite, primaryOffset.isFinite else { return nil }
        self.key = key
        estimatedDimensions = estimated
        isLeading = primary.leading
        reservedLength = item.extendsBoundary ? axis.primary(size) : 0
        zIndex = item.zIndex
        pins = item.pinToVisibleBounds
        let frame = item.contentFrame(in: CGRect(origin: axis.point(primary: 0, cross: crossOrigin), size: size))
        guard !frame.isEmpty, frame.minX.isFinite, frame.minY.isFinite, frame.width.isFinite, frame.height.isFinite else {
            return nil
        }
        self.size = frame.size
        self.crossOrigin = axis.cross(frame.origin)
        self.primaryOffset = primaryOffset + axis.primary(frame.origin)
    }

    func place(itemsStart: CGFloat, itemsEnd: CGFloat, axis: UICollectionViewFlowLayout.ScrollDirection)
        -> CollectionSupplementaryLayout? {
        let naturalPrimary = isLeading ? itemsStart - reservedLength : itemsEnd - (reservedLength == 0 ? axis.primary(size) : 0)
        let primary = naturalPrimary + primaryOffset
        guard primary.isFinite else { return nil }
        let frame = CGRect(origin: axis.point(primary: primary, cross: crossOrigin), size: size)
        let pin: CollectionSupplementaryLayout.Pin? = if !pins {
            nil
        } else if isLeading {
            .leading(limit: itemsEnd - axis.primary(size))
        } else {
            .trailing(limit: itemsStart)
        }
        return CollectionSupplementaryLayout(key: key, naturalFrame: frame, zIndex: zIndex, pin: pin,
                                             estimatedDimensions: estimatedDimensions)
    }
}
#endif
