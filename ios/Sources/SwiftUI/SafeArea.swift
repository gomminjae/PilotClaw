#if os(WASI)
import SwiftOpenUI

extension View {
    public func edgesIgnoringSafeArea(_ edges: Edge.Set) -> IgnoresSafeAreaView<Self> {
        ignoresSafeArea(.all, edges: edges)
    }
}

extension Edge.Set {
    var previewEdgeNames: [String] {
        let names: [(Edge.Set, String)] = [
            (.top, "top"), (.leading, "leading"), (.bottom, "bottom"), (.trailing, "trailing"),
        ]
        return names.compactMap { contains($0.0) ? $0.1 : nil }
    }
}

@MainActor
protocol PreviewIgnoresSafeArea {
    var previewContent: any View { get }
    var previewRegions: SafeAreaRegions { get }
    var previewEdges: [String] { get }
}

extension IgnoresSafeAreaView: PreviewIgnoresSafeArea {
    var previewContent: any View { content }
    var previewRegions: SafeAreaRegions { regions }
    var previewEdges: [String] { edges.previewEdgeNames }
}

@MainActor
protocol PreviewSafeAreaInset {
    var previewContent: any View { get }
    var previewInset: any View { get }
    var previewEdge: String { get }
    var previewAlignment: String { get }
    var previewSpacing: Double { get }
}

extension SafeAreaInsetView: PreviewSafeAreaInset {
    var previewContent: any View { content }
    var previewInset: any View { inset }
    var previewEdge: String {
        switch edge {
        case .top: "top"
        case .leading: "leading"
        case .bottom: "bottom"
        case .trailing: "trailing"
        }
    }

    var previewAlignment: String {
        switch alignment {
        case .horizontal(let horizontal):
            switch horizontal {
            case .leading: "start"
            case .center: "center"
            case .trailing: "end"
            }
        case .vertical(let vertical):
            vertical.previewAlignment
        }
    }

    // UIHostingController on iOS reserves 8 points on either axis for nil.
    var previewSpacing: Double { Double(proposedSpacing ?? 8) }
}
#endif
