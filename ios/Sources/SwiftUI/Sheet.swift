#if os(WASI)
import SwiftOpenUI

public struct PresentationDetent: Hashable, Sendable {
    private enum Kind: Hashable, Sendable {
        case height(Double), medium, large
    }

    private let kind: Kind

    public static let medium = Self(kind: .medium)
    public static let large = Self(kind: .large)

    public static func height(_ height: CGFloat) -> Self {
        Self(kind: .height(height.isFinite ? max(0, Double(height)) : 0))
    }

    func height(in viewport: Double) -> Double {
        // A browser viewport has no system safe-area insets. Leave room above the large sheet.
        let maximum = max(1, viewport - 12)
        switch kind {
        case .height(let height): return min(maximum, max(1, height))
        case .medium: return maximum / 2
        case .large: return maximum
        }
    }

    func precedes(_ other: Self, in viewport: Double) -> Bool {
        let height = height(in: viewport)
        let otherHeight = other.height(in: viewport)
        if height != otherHeight { return height < otherHeight }
        // Resolve equal physical heights consistently, including fixed detents clamped by the viewport.
        switch (kind, other.kind) {
        case (.height(let a), .height(let b)): return a < b
        case (.height, _), (.medium, .large): return true
        default: return false
        }
    }
}

struct SheetOptions {
    enum Option {
        case detents(Set<PresentationDetent>, Binding<PresentationDetent>?)
        case cornerRadius(Double)
        case dragIndicator(Visibility)
        case interactiveDismissDisabled(Bool)
        case background(Color)
    }

    private(set) var detents: (Set<PresentationDetent>, Binding<PresentationDetent>?)?
    private(set) var cornerRadius: Double?
    private(set) var dragIndicator: Visibility?
    private(set) var interactiveDismissDisabled: Bool?
    private(set) var background: Color?

    static let defaultCornerRadius = 32.0

    mutating func collect(_ option: Option) {
        switch option {
        case .detents(let values, let selection): detents = detents ?? (values, selection)
        case .cornerRadius(let radius): cornerRadius = cornerRadius ?? radius
        case .dragIndicator(let visibility): dragIndicator = dragIndicator ?? visibility
        case .interactiveDismissDisabled(let disabled): interactiveDismissDisabled = interactiveDismissDisabled ?? disabled
        case .background(let color): background = background ?? color
        }
    }
}

@MainActor
protocol PreviewSheetOption {
    var sheetContent: any View { get }
    var sheetOption: SheetOptions.Option { get }
}

private struct SheetOptionView<Content: View>: View, PreviewSheetOption {
    let content: Content
    let sheetOption: SheetOptions.Option
    var sheetContent: any View { content }
    var body: Never { fatalError("SheetOptionView is a primitive view") }
}

extension View {
    public func presentationDetents(_ detents: Set<PresentationDetent>) -> some View {
        SheetOptionView(content: self, sheetOption: .detents(detents, nil))
    }

    public func presentationDetents(_ detents: Set<PresentationDetent>, selection: Binding<PresentationDetent>) -> some View {
        SheetOptionView(content: self, sheetOption: .detents(detents, selection))
    }

    public func presentationCornerRadius(_ cornerRadius: CGFloat?) -> some View {
        let radius = cornerRadius.flatMap { $0.isFinite ? max(0, Double($0)) : nil }
        return SheetOptionView(content: self, sheetOption: .cornerRadius(radius ?? SheetOptions.defaultCornerRadius))
    }

    public func presentationDragIndicator(_ visibility: Visibility) -> some View {
        SheetOptionView(content: self, sheetOption: .dragIndicator(visibility))
    }

    public func interactiveDismissDisabled(_ isDisabled: Bool = true) -> some View {
        SheetOptionView(content: self, sheetOption: .interactiveDismissDisabled(isDisabled))
    }

    public func presentationBackground(_ color: Color) -> some View {
        SheetOptionView(content: self, sheetOption: .background(color))
    }
}
#endif
