#if os(WASI)
import SwiftOpenUI

extension NavigationStack {
    public init<Path>(
        path: Binding<Path>,
        @ViewBuilder root: () -> Content
    ) where Path: MutableCollection & RandomAccessCollection & RangeReplaceableCollection, Path.Element: Hashable {
        let erased = Binding<NavigationPath>(
            get: {
                var result = NavigationPath()
                result.elements = path.wrappedValue.map { AnyHashable($0) }
                return result
            },
            set: { updated in
                var result = Path()
                for route in updated.elements {
                    guard let element = route.base as? Path.Element else { return }
                    result.append(element)
                }
                path.wrappedValue = result
            }
        )
        self.init(path: erased, root: root)
    }
}

public enum NavigationBarItem {
    public enum TitleDisplayMode {
        case automatic, inline, large
    }
}

private struct NavigationBarModifier<Content: View>: View {
    typealias Body = Never
    let content: Content
    let displayMode: NavigationBarItem.TitleDisplayMode?
    let backHidden: Bool?
    let barHidden: Bool?

    var body: Never { fatalError("NavigationBarModifier is a primitive view") }
}

extension View {
    public func navigationDestination<Destination: View>(
        isPresented: Binding<Bool>, @ViewBuilder destination: () -> Destination
    ) -> some View {
        let content = destination()
        return BoundNavigationDestination(content: self) { source in
            guard isPresented.wrappedValue else { return nil }
            return NavigationPresentation(id: .init(source: source, item: nil), makeView: { content }) {
                if isPresented.wrappedValue { isPresented.wrappedValue = false }
            }
        }
    }

    public func navigationDestination<Item: Hashable, Destination: View>(
        item: Binding<Item?>, @ViewBuilder destination: @escaping (Item) -> Destination
    ) -> some View {
        BoundNavigationDestination(content: self) { source in
            guard let value = item.wrappedValue else { return nil }
            return NavigationPresentation(id: .init(source: source, item: AnyHashable(value)),
                                          makeView: { destination(value) }) {
                if item.wrappedValue == value { item.wrappedValue = nil }
            }
        }
    }

    public func navigationBarTitleDisplayMode(_ displayMode: NavigationBarItem.TitleDisplayMode) -> some View {
        NavigationBarModifier(content: self, displayMode: displayMode, backHidden: nil, barHidden: nil)
    }

    public func navigationBarBackButtonHidden(_ hidesBackButton: Bool = true) -> some View {
        NavigationBarModifier(content: self, displayMode: nil, backHidden: hidesBackButton, barHidden: nil)
    }

    public func navigationBarHidden(_ hidden: Bool) -> some View {
        NavigationBarModifier(content: self, displayMode: nil, backHidden: nil, barHidden: hidden)
    }
}

@MainActor
protocol PreviewNavigationStack {
    var navigationRoot: any View { get }
    var navigationBinding: Binding<NavigationPath>? { get }
}

extension NavigationStack: PreviewNavigationStack {
    var navigationRoot: any View { content }
    var navigationBinding: Binding<NavigationPath>? { pathBinding }
}

@MainActor
protocol PreviewNavigationLink {
    var navigationLabel: any View { get }
    var navigationValue: AnyHashable? { get }
    func navigationDestinationView() -> any View
}

extension NavigationLink: PreviewNavigationLink {
    var navigationLabel: any View { labelView.wrapped }
    var navigationValue: AnyHashable? { pushValue }
    func navigationDestinationView() -> any View { destination() }
}

@MainActor
protocol PreviewBoundNavigationDestination {
    var navigationContent: any View { get }
    func presentation(source: UInt32) -> NavigationPresentation?
}

private struct BoundNavigationDestination<Content: View>: View, PreviewBoundNavigationDestination {
    let content: Content
    let resolve: (UInt32) -> NavigationPresentation?

    var navigationContent: any View { content }
    func presentation(source: UInt32) -> NavigationPresentation? { resolve(source) }
    var body: Never { fatalError("BoundNavigationDestination is a primitive view") }
}

@MainActor
protocol PreviewNavigationDestination {
    var navigationContent: any View { get }
    var navigationType: ObjectIdentifier { get }
    func destinationView(for value: AnyHashable) -> (any View)?
}

extension NavigationDestinationModifier: PreviewNavigationDestination {
    var navigationContent: any View { content }
    var navigationType: ObjectIdentifier { ObjectIdentifier(dataType) }

    func destinationView(for value: AnyHashable) -> (any View)? {
        guard let data = value.base as? D else { return nil }
        return destination(data)
    }
}

@MainActor
protocol PreviewNavigationTitle: NavigationTitled {
    var titledContent: any View { get }
}

extension TitledView: PreviewNavigationTitle {
    var titledContent: any View { content }
}

@MainActor
protocol PreviewNavigationBar {
    var barContent: any View { get }
    func update(_ bar: inout NavigationBar)
}

extension NavigationBarModifier: PreviewNavigationBar {
    var barContent: any View { content }

    func update(_ bar: inout NavigationBar) {
        if let displayMode, displayMode != .automatic { bar.displayMode = displayMode }
        if let backHidden { bar.backHidden = backHidden }
        if let barHidden { bar.hidden = barHidden }
    }
}

struct NavigationBar {
    var title: String?
    var displayMode: NavigationBarItem.TitleDisplayMode = .large
    var backHidden = false
    var hidden = false
    var chrome: [NavigationChrome] = []
}

struct NavigationRoute: Hashable {
    let value: AnyHashable
    let type: ObjectIdentifier

    init(_ value: AnyHashable) {
        self.value = value
        type = ObjectIdentifier(Swift.type(of: value.base))
    }
}

struct NavigationPresentation {
    struct ID: Hashable {
        let source: UInt32
        let item: AnyHashable?
    }

    let id: ID
    let environment: EnvironmentValues
    let makeView: @MainActor () -> any View
    let dismiss: (@MainActor () -> Void)?

    @MainActor
    init(id: ID, makeView: @escaping @MainActor () -> any View, dismiss: (@MainActor () -> Void)?) {
        let environment = getCurrentEnvironment()
        self.id = id
        self.environment = environment
        self.makeView = makeView
        self.dismiss = dismiss.map { dismiss in
            { @MainActor in withPreviewEnvironment(environment, dismiss) }
        }
    }
}

// The application's path contains only values. The stack owns the view destinations above it.
@MainActor
final class NavigationStackState {
    let localPath: Binding<NavigationPath>
    var values: [NavigationRoute] = []
    var presentations: [(id: NavigationPresentation.ID, dismiss: (@MainActor () -> Void)?)] = []
    var pendingDismissals: Set<NavigationPresentation.ID> = []
    var activePage: UInt32?

    init() {
        var path = NavigationPath()
        localPath = Binding(get: { path }, set: { path = $0 })
    }
}

@MainActor
final class NavigationContext {
    private let path: Binding<NavigationPath>
    private let state: NavigationStackState
    let values: [NavigationRoute]
    let advanceColumn: (@MainActor () -> Void)?
    var bar = NavigationBar()
    var destinations: [ObjectIdentifier: (AnyHashable) -> (any View)?] = [:]
    var page: UInt32 = 0
    private var previous: ArraySlice<NavigationPresentation.ID>
    private var discarded: Set<NavigationPresentation.ID>
    private var available: [NavigationPresentation] = []
    private var displayed: [NavigationPresentation] = []

    init(binding: Binding<NavigationPath>?, state: NavigationStackState,
         advanceColumn: (@MainActor () -> Void)?) {
        self.state = state
        self.advanceColumn = advanceColumn
        path = binding ?? state.localPath
        values = path.wrappedValue.elements.map(NavigationRoute.init)
        previous = ArraySlice(state.presentations.map(\.id))
        discarded = state.pendingDismissals
        if values != state.values { discardPrevious() }
    }

    func register(_ presentation: NavigationPresentation) {
        available.append(presentation)
    }

    func selectionAction(_ action: @escaping @MainActor () -> Void) -> @MainActor () -> Void {
        let advance = advanceColumn
        return pageAction { _, _ in
            action()
            advance?()
        }
    }

    func linkAction(source: UInt32, value: AnyHashable?, makeView: @escaping @MainActor () -> any View)
        -> @MainActor () -> Void {
        let id = NavigationPresentation.ID(source: source, item: nil)
        if value == nil, previous.contains(id) {
            register(NavigationPresentation(id: id, makeView: makeView, dismiss: nil))
        }
        return pageAction { state, path in
            if let value {
                path.wrappedValue.elements.append(value)
            } else {
                state.presentations.append((id, nil))
                state.activePage = nil
            }
        }
    }

    func nextPresentation() -> NavigationPresentation? {
        // Try the existing stack order before taking newly activated bindings. If a covered
        // presentation goes away or changes item, the pages above it go away with it.
        if let expected = previous.popFirst() {
            if let index = available.firstIndex(where: { $0.id.source == expected.source }) {
                let next = available.remove(at: index)
                if next.id != expected { discardPrevious() }
                displayed.append(next)
                return next
            }
            discardPrevious()
        }
        guard let index = available.firstIndex(where: { $0.dismiss != nil && !discarded.contains($0.id) }) else {
            return nil
        }
        let next = available.remove(at: index)
        displayed.append(next)
        return next
    }

    func popAction(presentation: NavigationPresentation?) -> @MainActor () -> Void {
        let popsView = presentation != nil
        let dismiss = presentation?.dismiss
        return pageAction { state, path in
            if let dismiss {
                dismiss()
            } else if popsView {
                state.presentations.removeLast()
                state.activePage = nil
            } else {
                path.wrappedValue.removeLast()
            }
        }
    }

    func commit() -> [@MainActor () -> Void] {
        let retained = Set(displayed.map(\.id.source))
        let removed = state.presentations.reversed().filter { !retained.contains($0.id.source) }
        state.values = values
        state.presentations = displayed.map { ($0.id, $0.dismiss) }
        state.activePage = page
        return removed.compactMap { route in
            guard let dismiss = route.dismiss else { return nil }
            let id = route.id
            // A layout pass can run before the dismissal callback updates the binding.
            state.pendingDismissals.insert(id)
            return { [weak state] in
                dismiss()
                state?.pendingDismissals.remove(id)
            }
        }
    }

    private func discardPrevious() {
        discarded.formUnion(previous)
        previous = []
    }

    private func pageAction(
        _ action: @escaping @MainActor (NavigationStackState, Binding<NavigationPath>) -> Void
    ) -> @MainActor () -> Void {
        let (page, path, values) = (page, path, values)
        return { [weak state] in
            guard let state, state.activePage == page,
                  path.wrappedValue.elements.map(NavigationRoute.init) == values else { return }
            action(state, path)
        }
    }
}
#endif
