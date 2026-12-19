#if os(WASI)
import SwiftOpenUI

public struct TabView<SelectionValue: Hashable, Content: View>: View {
    private let selection: Binding<SelectionValue>?
    private let content: Content
    @State private var active: PreviewTabKey? = nil

    public init(selection: Binding<SelectionValue>?, @ViewBuilder content: () -> Content) {
        self.selection = selection
        self.content = content()
    }

    public init(@ViewBuilder content: () -> Content) where SelectionValue == Int {
        self.init(selection: nil, content: content)
    }

    public var body: Never { fatalError("TabView is a primitive view.") }
}

public struct Tab<SelectionValue: Hashable, Content: View>: View, PreviewTabItem {
    let tabTitle: String
    let value: SelectionValue?
    let content: Content

    public init(_ title: String, value: SelectionValue, @ViewBuilder content: () -> Content) {
        tabTitle = title
        self.value = value
        self.content = content()
    }

    public init(_ title: String, @ViewBuilder content: () -> Content) where SelectionValue == Int {
        tabTitle = title
        value = nil
        self.content = content()
    }

    public init(_ title: String, systemImage _: String, value: SelectionValue, @ViewBuilder content: () -> Content) {
        self.init(title, value: value, content: content)
    }

    public init(_ title: String, systemImage _: String, @ViewBuilder content: () -> Content) where SelectionValue == Int {
        self.init(title, content: content)
    }

    public var body: Never { fatalError("Tab is a primitive view.") }
    var tabContent: any View { content }
    var tabValue: AnyHashable? { value.map(AnyHashable.init) }
}

extension View {
    public func tabItem<Label: View>(@ViewBuilder _ label: () -> Label) -> some View {
        TabItemView(content: self, label: label())
    }
}

@MainActor
private protocol PreviewTabItem {
    var tabTitle: String { get }
    var tabContent: any View { get }
    var tabValue: AnyHashable? { get }
}

private struct TabItemView<Content: View, Label: View>: View, PreviewTabItem {
    let content: Content
    let label: Label

    var body: Never { fatalError("A tab label is interpreted by TabView.") }
    var tabTitle: String { tabLabel(label) ?? "" }
    var tabContent: any View { content }
    var tabValue: AnyHashable? { nil }
}

@MainActor
private func tabLabel(_ view: any View) -> String? {
    if let text = view as? Text { return text.content }
    if let label = view as? Label { return label.title }
    return stackElements(of: view)?.lazy.compactMap { tabLabel($0.view) }.first
}

enum PreviewTabKey: Hashable {
    case tag(AnyHashable)
    case position(ViewPath)
}

struct PreviewTabPage {
    let key: PreviewTabKey
    let value: AnyHashable
    let title: String
    let content: any View
}

@MainActor
protocol PreviewTabs {
    var tabPages: [PreviewTabPage] { get }
    func isSelected(_ page: PreviewTabPage) -> Bool
    func select(_ page: PreviewTabPage)
}

extension TabView: PreviewTabs {
    var tabPages: [PreviewTabPage] {
        let children = stackElements(of: content) ?? [(ViewPath([.child(0)]), content as any View)]
        return children.enumerated().compactMap { index, child in
            var view = child.view
            var title: String?
            var tag: AnyHashable?
            while true {
                if let tagged = view as? any AnyTagView {
                    tag = tag ?? tagged.anyTagValue
                    view = tagged.anyTagContent
                } else if let item = view as? any PreviewTabItem {
                    title = title ?? item.tabTitle
                    tag = tag ?? item.tabValue
                    view = item.tabContent
                } else {
                    break
                }
            }
            guard !(view is EmptyView) else { return nil }
            return PreviewTabPage(key: tag.map(PreviewTabKey.tag) ?? .position(child.path),
                                  value: tag ?? AnyHashable(index),
                                  title: title.flatMap { $0.isEmpty ? nil : $0 } ?? "Tab \(index + 1)",
                                  content: view)
        }
    }

    func isSelected(_ page: PreviewTabPage) -> Bool {
        if let selection { return AnyHashable(selection.wrappedValue) == page.value }
        return active == page.key
    }

    func select(_ page: PreviewTabPage) {
        if let selection {
            if let value = page.value.base as? SelectionValue, selection.wrappedValue != value {
                selection.wrappedValue = value
            }
        } else {
            active = page.key
        }
    }
}
#endif
