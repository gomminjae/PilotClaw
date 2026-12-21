#if os(WASI)
import SwiftOpenUI

extension ToolbarItemPlacement {
    public static var automatic: Self { .primaryAction }
    public static var topBarLeading: Self { .leading }
    public static var topBarTrailing: Self { .trailing }
    public static var navigationBarLeading: Self { .leading }
    public static var navigationBarTrailing: Self { .trailing }
    public static var navigation: Self { .leading }
    public static var cancellationAction: Self { .leading }
    public static var confirmationAction: Self { .trailing }
    public static var destructiveAction: Self { .trailing }
    public static var secondaryAction: Self { .trailing }
    public static var status: Self { .bottomBar }

    var region: ToolbarRegion {
        switch self {
        case .leading: .leading
        case .principal: .center
        case .trailing, .primaryAction: .trailing
        case .bottomBar: .bottom
        }
    }
}

enum ToolbarRegion { case leading, center, trailing, bottom }

// Toolbar content is already flattened into actions when the preview lays out each group.
public typealias ToolbarItemGroup<Content: View> = ToolbarItem<Content>

extension ToolbarContentBuilder {
    @MainActor
    public static func buildExpression<Content: View>(_ content: Content) -> ToolbarContent {
        ToolbarContent(items: [AnyToolbarItem(ToolbarItem { content })])
    }
}

extension SearchFieldPlacement {
    public static var navigationBarDrawer: Self { .navigationBarDrawer(displayMode: .automatic) }
}

extension View {
    public func searchable(
        text: Binding<String>, placement: SearchFieldPlacement = .automatic, prompt: Text?
    ) -> SearchableView<Self> {
        searchable(text: text, placement: placement, prompt: prompt?.content ?? "Search")
    }
}

struct PreviewSearchField {
    let text: Binding<String>
    let placement: SearchFieldPlacement
    let prompt: String
}

@MainActor
protocol PreviewNavigationChrome {
    var chromeContent: any View { get }
    var items: [AnyToolbarItem] { get }
    var search: PreviewSearchField? { get }
}

extension ToolbarView: PreviewNavigationChrome {
    var chromeContent: any View { content }
    var items: [AnyToolbarItem] { toolbarItems }
    var search: PreviewSearchField? { nil }
}

extension SearchableView: PreviewNavigationChrome {
    var chromeContent: any View { content }
    var items: [AnyToolbarItem] { [] }
    var search: PreviewSearchField? { PreviewSearchField(text: text, placement: placement, prompt: prompt) }
}

@MainActor
final class NavigationChrome {
    let items: [AnyToolbarItem]
    let search: PreviewSearchField?
    let environment = getCurrentEnvironment()
    let enabled: Bool
    let typography: FontContext
    let path: ViewPath
    var consumed = false

    init(_ modifier: any PreviewNavigationChrome, path: ViewPath, enabled: Bool, typography: FontContext) {
        items = modifier.items
        search = modifier.search
        self.path = path
        self.enabled = enabled
        self.typography = typography
    }
}

struct NavigationLeadingButton {
    let label: String
    let glyph: String
    var isBack = false
    let action: @MainActor () -> Void

    static func back(_ action: @escaping @MainActor () -> Void) -> Self {
        Self(label: "Back", glyph: "‹", isBack: true, action: action)
    }
}
#endif
