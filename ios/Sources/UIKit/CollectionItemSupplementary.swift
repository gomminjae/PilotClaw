#if os(WASI)
import Foundation

public struct NSDirectionalRectEdge: OptionSet, Sendable {
    public let rawValue: UInt

    public init(rawValue: UInt) { self.rawValue = rawValue }

    public static let top = Self(rawValue: 1 << 0)
    public static let leading = Self(rawValue: 1 << 1)
    public static let bottom = Self(rawValue: 1 << 2)
    public static let trailing = Self(rawValue: 1 << 3)
    public static let all: Self = [.top, .leading, .bottom, .trailing]
}

public final class NSCollectionLayoutAnchor: NSObject {
    public let edges: NSDirectionalRectEdge
    public let offset: CGPoint
    public let isFractionalOffset: Bool
    public var isAbsoluteOffset: Bool { !isFractionalOffset }

    public convenience init(edges: NSDirectionalRectEdge) {
        self.init(edges: edges, absoluteOffset: .zero)
    }

    public convenience init(edges: NSDirectionalRectEdge, absoluteOffset: CGPoint) {
        self.init(edges: edges, offset: absoluteOffset, fractional: false)
    }

    public convenience init(edges: NSDirectionalRectEdge, fractionalOffset: CGPoint) {
        self.init(edges: edges, offset: fractionalOffset, fractional: true)
    }

    private init(edges: NSDirectionalRectEdge, offset: CGPoint, fractional: Bool) {
        self.edges = edges
        self.offset = offset
        isFractionalOffset = fractional
    }

    fileprivate func point(in size: CGSize, offsetRelativeTo badge: CGSize) -> CGPoint {
        let x = coordinate(in: size.width, start: edges.contains(.leading), end: edges.contains(.trailing))
        let y = coordinate(in: size.height, start: edges.contains(.top), end: edges.contains(.bottom))
        return CGPoint(x: x + offset.x * (isFractionalOffset ? badge.width : 1),
                       y: y + offset.y * (isFractionalOffset ? badge.height : 1))
    }

    private func coordinate(in length: CGFloat, start: Bool, end: Bool) -> CGFloat {
        if start == end { return length / 2 }
        return start ? 0 : length
    }
}

extension NSRectAlignment {
    var anchorEdges: NSDirectionalRectEdge {
        switch self {
        case .none: []
        case .top: [.top]
        case .topLeading: [.top, .leading]
        case .leading: [.leading]
        case .bottomLeading: [.bottom, .leading]
        case .bottom: [.bottom]
        case .bottomTrailing: [.bottom, .trailing]
        case .trailing: [.trailing]
        case .topTrailing: [.top, .trailing]
        }
    }
}

struct CollectionItemSupplementary {
    let kind: String
    private let layoutSize: NSCollectionLayoutSize
    private let containerAnchor: NSCollectionLayoutAnchor
    private let itemAnchor: NSCollectionLayoutAnchor
    private let insets: NSDirectionalEdgeInsets
    private let zIndex: Int

    @MainActor
    init(_ item: NSCollectionLayoutSupplementaryItem) {
        kind = item.elementKind
        layoutSize = item.layoutSize
        containerAnchor = item.containerAnchor
        itemAnchor = item.itemAnchor ?? NSCollectionLayoutAnchor(edges: item.containerAnchor.edges)
        insets = item.contentInsets
        zIndex = item.zIndex
    }

    func layout(relativeTo cell: CGRect, path: IndexPath) -> CollectionSupplementaryLayout? {
        guard let frame = frame(relativeTo: cell) else { return nil }
        return .init(key: .init(kind: kind, path: path), naturalFrame: frame, zIndex: zIndex, pin: nil)
    }

    fileprivate func frame(relativeTo cell: CGRect) -> CGRect? {
        let size = layoutSize.resolve(in: cell.size)
        let host = containerAnchor.point(in: cell.size, offsetRelativeTo: size)
        let badge = itemAnchor.point(in: size, offsetRelativeTo: size)
        let origin = CGPoint(x: cell.minX + host.x - badge.x, y: cell.minY + host.y - badge.y)
        let frame = insets.inset(CGRect(origin: origin, size: size))
        guard !frame.isEmpty, frame.minX.isFinite, frame.minY.isFinite,
              frame.maxX.isFinite, frame.maxY.isFinite else { return nil }
        return frame
    }
}

struct CollectionItemTemplate {
    let frame: CGRect
    let supplementary: [CollectionItemSupplementary]

    func supplementaryBleed(measuredRange: ClosedRange<CGFloat>?) -> CGSize {
        var parents = [frame]
        if let measuredRange {
            for height in [measuredRange.lowerBound, measuredRange.upperBound] where height != frame.height {
                var adjusted = frame
                adjusted.size.height = height
                parents.append(adjusted)
            }
        }
        var width: CGFloat = 0
        var height: CGFloat = 0
        for parent in parents {
            for item in supplementary {
                guard let badge = item.frame(relativeTo: parent) else { continue }
                width = max(width, parent.minX - badge.minX, badge.maxX - parent.maxX)
                height = max(height, parent.minY - badge.minY, badge.maxY - parent.maxY)
            }
        }
        return CGSize(width: width, height: height)
    }
}
#endif
