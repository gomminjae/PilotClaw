#if os(WASI)
import PilotClawRuntime
import SwiftOpenUI

extension App {
    @MainActor
    public static func main() {
        let scene = Self().body
        guard let window = scene as? any PreviewWindow else {
            Preview.open { _ in
                throw PreviewFailure("PilotClaw requires a WindowGroup, found \(type(of: scene)).")
            }
            return
        }
        var session = Session(root: window.previewRoot, title: window.previewTitle)
        Preview.open { _ in try session.screen() }
    }
}

private protocol PreviewWindow {
    var previewRoot: any View { get }
    var previewTitle: String { get }
}

extension WindowGroup: PreviewWindow {
    fileprivate var previewRoot: any View { content }
    fileprivate var previewTitle: String { title }
}

@MainActor
private struct Session {
    let root: any View
    let title: String
    var storage: [ViewIdentity: [AnyStateStorage]] = [:]
    var controlIDs: [ViewIdentity: UInt32] = [:]
    var nextID: UInt32 = 1

    mutating func screen() throws -> Screen {
        var render = Render(previousStorage: storage, previousIDs: controlIDs, nextID: nextID)
        let tree = try render.render(root, at: .root, enabled: true)
        storage = render.storage
        controlIDs = render.ids
        nextID = render.nextID
        return Screen(title: title, root: tree, controls: render.controls)
    }
}

private protocol PreviewStack {
    var axis: String { get }
    var crossAlignment: String { get }
    var spacing: Int { get }
    var stackContent: any View { get }
}

extension VStack: PreviewStack {
    fileprivate var stackContent: any View { content }
    fileprivate var axis: String { "vertical" }
    fileprivate var crossAlignment: String {
        switch alignment {
        case .leading: "start"
        case .center: "center"
        case .trailing: "end"
        }
    }
}

extension HStack: PreviewStack {
    fileprivate var stackContent: any View { content }
    fileprivate var axis: String { "horizontal" }
    fileprivate var crossAlignment: String {
        switch alignment {
        case .top: "start"
        case .center: "center"
        case .bottom: "end"
        }
    }
}

private protocol PreviewScroll {
    var axes: Axis { get }
    var scrollContent: any View { get }
}

extension ScrollView: PreviewScroll {
    fileprivate var scrollContent: any View { content }
}

private protocol PreviewPadding {
    var paddedContent: any View { get }
    var top: Int { get }
    var bottom: Int { get }
    var leading: Int { get }
    var trailing: Int { get }
}

extension PaddedView: PreviewPadding {
    fileprivate var paddedContent: any View { content }
}

private protocol PreviewDisabled {
    var disabledContent: any View { get }
    var isDisabled: Bool { get }
}

extension DisabledView: PreviewDisabled {
    fileprivate var disabledContent: any View { content }
}

private struct UnsupportedView: Error, CustomStringConvertible {
    let name: String
    var description: String { "Unsupported SwiftUI view: \(name)." }
}

@MainActor
private struct Render {
    let previousStorage: [ViewIdentity: [AnyStateStorage]]
    let previousIDs: [ViewIdentity: UInt32]
    var nextID: UInt32
    var storage: [ViewIdentity: [AnyStateStorage]] = [:]
    var ids: [ViewIdentity: UInt32] = [:]
    var controls: [UInt32: Control] = [:]

    mutating func render<V: View>(_ view: V, at path: ViewPath, enabled: Bool) throws -> Element {
        guard path.components.count < 64 else {
            throw UnsupportedView(name: "view tree exceeds 64 levels")
        }
        let identity = ViewIdentity(path: path, type: V.self)
        let childPath = path.appending(.child(0))

        switch view {
        case let text as Text:
            return .text(id: id(for: identity), label: text.content)
        case let button as Button<Text>:
            let id = id(for: identity)
            if enabled { controls[id] = .tap { button.action() } }
            return .button(id: id, label: button.label.content, enabled: enabled)
        case let toggle as Toggle:
            let id = id(for: identity)
            if enabled { controls[id] = .tap { toggle.isOn.wrappedValue.toggle() } }
            return .toggle(id: id, label: toggle.label, checked: toggle.isOn.wrappedValue, enabled: enabled)
        case let field as TextField:
            let id = id(for: identity)
            if enabled { controls[id] = .edit { field.text.wrappedValue = $0 } }
            return .textField(id: id, label: field.title, value: field.text.wrappedValue, enabled: enabled)
        case let wrapper as any PreviewDisabled:
            return try render(wrapper.disabledContent, at: childPath, enabled: enabled && !wrapper.isDisabled)
        case let padding as any PreviewPadding:
            return try .padding(
                top: padding.top, bottom: padding.bottom, leading: padding.leading,
                trailing: padding.trailing, child: render(padding.paddedContent, at: childPath, enabled: enabled)
            )
        case let stack as any PreviewStack:
            let content = stack.stackContent
            let identified = stackElements(of: content) ?? [(ViewPath([.child(0)]), content)]
            let children = try renderChildren(identified, at: path, enabled: enabled)
            return .stack(axis: stack.axis, alignment: stack.crossAlignment,
                          spacing: resolveStackSpacing(stack.spacing), children: children)
        case let scroll as any PreviewScroll:
            guard scroll.axes == .vertical else {
                throw UnsupportedView(name: "ScrollView with horizontal scrolling")
            }
            return try .scroll(child: render(scroll.scrollContent, at: childPath, enabled: enabled))
        case is any TransparentMultiChildView, is EmptyView:
            let children = try renderChildren(identifiedChildren(of: view), at: path, enabled: enabled)
            return .stack(axis: "vertical", alignment: "center", spacing: 8, children: children)
        default:
            guard V.Body.self != Never.self else {
                throw UnsupportedView(name: String(describing: V.self))
            }
            restoreState(of: view, identity: identity)
            return try render(view.body, at: childPath, enabled: enabled)
        }
    }

    private mutating func renderChildren(_ children: [(path: ViewPath, view: any View)], at path: ViewPath,
                                         enabled: Bool) throws -> [Element] {
        var elements: [Element] = []
        for (childPath, child) in children {
            elements.append(try render(child, at: path + childPath, enabled: enabled))
        }
        return elements
    }

    private mutating func id(for identity: ViewIdentity) -> UInt32 {
        if let id = previousIDs[identity], ids[identity] == nil {
            ids[identity] = id
            return id
        }
        let id = nextID
        nextID += 1
        ids[identity] = id
        return id
    }

    private mutating func restoreState<V>(of view: V, identity: ViewIdentity) {
        let current = Mirror(reflecting: view).children.compactMap {
            ($0.value as? any AnyStateStorageProvider)?.anyStorage
        }
        guard !current.isEmpty, storage[identity] == nil else { return }
        if let previous = previousStorage[identity], previous.count == current.count {
            for (now, old) in zip(current, previous) where now !== old {
                now.restoreValue(from: old)
            }
        }
        storage[identity] = current
    }
}
#endif
