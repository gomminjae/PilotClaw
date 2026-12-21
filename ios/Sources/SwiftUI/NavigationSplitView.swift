#if os(WASI)
import SwiftOpenUI

@MainActor
protocol PreviewNavigationSplit {
    var columns: [(column: NavigationSplitViewColumn, root: any View)] { get }
    var columnVisibility: Binding<NavigationSplitViewVisibility>? { get }
    var preferredCompactColumn: Binding<NavigationSplitViewColumn>? { get }
    var sidebarWidth: Int { get }
}

extension NavigationSplitView: PreviewNavigationSplit {
    var columns: [(column: NavigationSplitViewColumn, root: any View)] {
        var columns: [(NavigationSplitViewColumn, any View)] = [(.sidebar, sidebar)]
        if hasContentColumn { columns.append((.content, content)) }
        columns.append((.detail, detail))
        return columns
    }
}

struct SplitNavigationState {
    @State var visibility = NavigationSplitViewVisibility.automatic
    @State var column = NavigationSplitViewColumn.sidebar
}

// Single-selection lists provide the binding shared by adjacent split columns.
extension List where Content == AnyView {
    public init<Selection: Hashable, Rows: View>(
        selection: Binding<Selection?>?, @ViewBuilder content: () -> Rows
    ) {
        let rows = content()
        self.init {
            AnyView(SplitSelectionRows(content: rows, selection: selection.map(SplitSelection.init)))
        }
    }

    public init<Data: RandomAccessCollection, Row: View>(
        _ data: Data, selection: Binding<Data.Element.ID?>?, @ViewBuilder rowContent: @escaping (Data.Element) -> Row
    ) where Data.Element: Identifiable {
        self.init(data, id: \.id, selection: selection, rowContent: rowContent)
    }

    public init<Data: RandomAccessCollection, ID: Hashable, Row: View>(
        _ data: Data, id: KeyPath<Data.Element, ID>, selection: Binding<ID?>?,
        @ViewBuilder rowContent: @escaping (Data.Element) -> Row
    ) {
        self.init(selection: selection) {
            ForEach(Array(data), id: id) { row in rowContent(row).tag(row[keyPath: id]) }
        }
    }
}

struct SplitSelectionRows: View {
    let content: any View
    let selection: SplitSelection?
    var body: Never { fatalError("SplitSelectionRows is a primitive view") }
}

@MainActor
struct SplitSelection {
    let contains: (AnyHashable) -> Bool
    let isSelected: (AnyHashable) -> Bool
    let select: (AnyHashable) -> Void

    init<Value: Hashable>(_ binding: Binding<Value?>) {
        contains = { $0.base is Value }
        isSelected = { value in (value.base as? Value).map { $0 == binding.wrappedValue } ?? false }
        select = { value in if let selected = value.base as? Value { binding.wrappedValue = selected } }
    }
}
#endif
