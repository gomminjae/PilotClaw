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
                result.elements = path.wrappedValue.map(AnyHashable.init)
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

protocol PreviewNavigationStack {
    var navigationRoot: any View { get }
    var navigationBinding: Binding<NavigationPath>? { get }
}

extension NavigationStack: PreviewNavigationStack {
    var navigationRoot: any View { content }
    var navigationBinding: Binding<NavigationPath>? { pathBinding }
}

protocol PreviewNavigationLink {
    var navigationLabel: any View { get }
    var navigationValue: AnyHashable? { get }
}

extension NavigationLink: PreviewNavigationLink {
    var navigationLabel: any View { labelView.wrapped }
    var navigationValue: AnyHashable? { pushValue }
}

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

protocol PreviewNavigationTitle: NavigationTitled {
    var titledContent: any View { get }
}

extension TitledView: PreviewNavigationTitle {
    var titledContent: any View { content }
}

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
}

struct NavigationRoute: Hashable {
    let value: AnyHashable
    let type: ObjectIdentifier

    init(_ value: AnyHashable) {
        self.value = value
        type = ObjectIdentifier(Swift.type(of: value.base))
    }
}

@MainActor
final class NavigationContext {
    let path: Binding<NavigationPath>
    var bar = NavigationBar()
    var destinations: [ObjectIdentifier: (AnyHashable) -> (any View)?] = [:]

    init(path: Binding<NavigationPath>) {
        self.path = path
    }
}

@MainActor
func withPreviewEnvironment<Value>(_ environment: EnvironmentValues, _ action: () throws -> Value) rethrows -> Value {
    let previous = getCurrentEnvironment()
    setCurrentEnvironment(environment)
    defer { setCurrentEnvironment(previous) }
    return try action()
}
#endif
