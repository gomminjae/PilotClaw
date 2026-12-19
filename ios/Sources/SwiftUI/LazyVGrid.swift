#if os(WASI)
import Foundation
import PilotClawRuntime
import SwiftOpenUI

public struct LazyVGrid<Content: View>: View {
    public typealias Body = Never

    let items: [GridItem]
    let alignment: HorizontalAlignment
    let spacing: CGFloat
    let pinnedViews: PinnedScrollableViews
    let content: Content

    public init(
        columns: [GridItem],
        alignment: HorizontalAlignment = .center,
        spacing: CGFloat? = nil,
        pinnedViews: PinnedScrollableViews = [],
        @ViewBuilder content: () -> Content
    ) {
        items = columns
        self.alignment = alignment
        self.spacing = spacing ?? 8
        self.pinnedViews = pinnedViews
        self.content = content()
    }

    public var body: Never { fatalError("LazyVGrid is a primitive view") }
}

@MainActor
protocol PreviewGrid {
    var gridColumns: [GridItem] { get }
    var gridAlignment: HorizontalAlignment { get }
    var gridSpacing: Double { get }
    var gridPins: PinnedScrollableViews { get }
    var gridRows: [(path: ViewPath, view: any View)] { get }
}

extension LazyVGrid: PreviewGrid {
    var gridColumns: [GridItem] { items }
    var gridAlignment: HorizontalAlignment { alignment }
    var gridSpacing: Double { spacing }
    var gridPins: PinnedScrollableViews { pinnedViews }
    var gridRows: [(path: ViewPath, view: any View)] {
        lazyStackRows(of: content).map { (ViewPath([.element($0.id)]), $0.view()) }
    }
}

extension SwiftOpenUI.LazyVGrid: PreviewGrid {
    var gridColumns: [GridItem] { gridItems }
    var gridAlignment: HorizontalAlignment { alignment }
    var gridSpacing: Double { spacing == stackDefaultSpacing ? 8 : Double(spacing) }
    var gridPins: PinnedScrollableViews { pinnedViews }
    var gridRows: [(path: ViewPath, view: any View)] {
        items.enumerated().map { index, item in
            let path = (item as? LazyStackRow).map { ViewPath([.element($0.id)]) } ?? ViewPath([.child(index)])
            return (path, contentBuilder(item))
        }
    }
}
#endif
