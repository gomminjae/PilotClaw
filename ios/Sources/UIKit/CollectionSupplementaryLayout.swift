#if os(WASI)
import Foundation

struct CollectionSupplementaryKey: Hashable {
    let kind: String
    let path: IndexPath
}

struct CollectionFittingDimensions: OptionSet, Sendable {
    let rawValue: UInt8
    static let width = Self(rawValue: 1 << 0)
    static let height = Self(rawValue: 1 << 1)
}

struct CollectionSupplementaryLayout {
    enum Pin {
        case leading(limit: CGFloat)
        case trailing(limit: CGFloat)
    }

    let key: CollectionSupplementaryKey
    let naturalFrame: CGRect
    let zIndex: Int
    let pin: Pin?
    var estimatedDimensions: CollectionFittingDimensions = []

    @MainActor
    func attributes(for frame: CGRect) -> UICollectionViewLayoutAttributes {
        let attributes = UICollectionViewLayoutAttributes(forSupplementaryViewOfKind: key.kind, with: key.path)
        attributes.frame = frame
        attributes.zIndex = zIndex
        attributes.estimatedDimensions = estimatedDimensions
        return attributes
    }

    func frame(in bounds: CGRect, axis: UICollectionViewFlowLayout.ScrollDirection) -> CGRect {
        guard let pin else { return naturalFrame }
        let natural = axis.primary(naturalFrame.origin)
        let length = axis.primary(naturalFrame.size)
        let start = axis.primary(bounds.origin)
        let end = start + axis.primary(bounds.size)
        let position = switch pin {
        case .leading(let limit):
            max(natural, min(limit, start))
        case .trailing(let limit):
            min(natural, max(limit, end - length))
        }
        let origin = axis.point(primary: position, cross: axis.cross(naturalFrame.origin))
        return CGRect(origin: origin, size: naturalFrame.size)
    }
}

extension CollectionSupplementaryLayout {
    static func elements(_ items: [CollectionSupplementaryLayout], in bounds: CGRect,
                         axis: UICollectionViewFlowLayout.ScrollDirection)
        -> [(item: CollectionSupplementaryLayout, frame: CGRect)] {
        var visited: Set<CollectionSupplementaryKey> = []
        return items.enumerated().compactMap { offset, item -> (Int, CollectionSupplementaryLayout, CGRect)? in
            let frame = item.frame(in: bounds, axis: axis)
            guard frame.intersects(bounds), visited.insert(item.key).inserted else { return nil }
            return (offset, item, frame)
        }.sorted {
            $0.1.zIndex == $1.1.zIndex ? $0.0 < $1.0 : $0.1.zIndex < $1.1.zIndex
        }.map { ($0.1, $0.2) }
    }
}
#endif
