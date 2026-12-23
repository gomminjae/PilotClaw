#if os(WASI)
import Foundation

typealias CollectionItemFrame = (path: IndexPath, frame: CGRect)

struct OrthogonalCollectionSection {
    let frame: CGRect
    let axis: UICollectionViewFlowLayout.ScrollDirection
    let contentSize: CGSize
    let leadingPadding: CGFloat
    let snapInterval: CGFloat?

    init(frame: CGRect, axis: UICollectionViewFlowLayout.ScrollDirection, groupLength: CGFloat,
         stride: CGFloat, itemsLength: CGFloat, behavior: UICollectionLayoutSectionOrthogonalScrollingBehavior) {
        self.frame = frame
        self.axis = axis
        let viewportLength = axis.primary(frame.size)
        leadingPadding = behavior == .groupPagingCentered ? max(0, (viewportLength - groupLength) / 2) : 0
        contentSize = axis.size(primary: itemsLength + 2 * leadingPadding, cross: axis.cross(frame.size))
        switch behavior {
        case .none, .continuous: snapInterval = nil
        case .paging: snapInterval = viewportLength
        case .continuousGroupLeadingBoundary, .groupPaging, .groupPagingCentered: snapInterval = stride
        }
    }

    func offset(at primary: CGFloat) -> CGPoint {
        let limit = max(0, axis.primary(contentSize) - axis.primary(frame.size))
        return axis.point(primary: min(max(0, primary), limit), cross: 0)
    }
}

@MainActor
final class OrthogonalCollectionScrollView: UIScrollView {
    weak var collection: UICollectionView?
    override var updatesPreviewOnScroll: Bool { true }
    override var previewScrollSnapInterval: CGFloat? { isReordering ? nil : interval }
    var isReordering = false
    private var interval: CGFloat?

    func apply(_ section: OrthogonalCollectionSection, scrollEnabled: Bool) {
        if frame != section.frame { frame = section.frame }
        contentSize = section.contentSize
        interval = section.snapInterval
        isScrollEnabled = scrollEnabled
        let offset = section.offset(at: section.axis.primary(contentOffset))
        if contentOffset != offset { contentOffset = offset }
    }
}
#endif
