#if os(WASI)
import Foundation

struct CollectionSupplementaryKey: Hashable {
    let kind: String
    let path: IndexPath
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
#endif
