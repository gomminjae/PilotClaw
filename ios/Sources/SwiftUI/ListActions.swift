#if os(WASI)
import PilotClawRuntime
import SwiftOpenUI

struct SwipeActionsView<Content: View, Actions: View>: View, PreviewSwipeActions, @preconcurrency _DistributableModifierView {
    let content: Content
    let actions: Actions
    let edge: HorizontalEdge
    let allowsFullSwipe: Bool

    @MainActor var rowContent: any View { content }
    @MainActor var actionContent: any View { actions }
    var _distributableContent: any View { content }

    func _applied(to child: any View) -> any View {
        func wrap<Child: View>(_ child: Child) -> some View {
            SwipeActionsView<Child, Actions>(content: child, actions: actions, edge: edge, allowsFullSwipe: allowsFullSwipe)
        }
        return wrap(child)
    }

    var body: some View { content }
}

@MainActor
protocol PreviewSwipeActions {
    var rowContent: any View { get }
    var actionContent: any View { get }
    var edge: HorizontalEdge { get }
    var allowsFullSwipe: Bool { get }
}

public struct RefreshAction: Sendable {
    let action: @Sendable () async -> Void

    public func callAsFunction() async {
        await action()
    }
}

private struct RefreshKey: EnvironmentKey {
    static let defaultValue: RefreshAction? = nil
}

extension EnvironmentValues {
    public fileprivate(set) var refresh: RefreshAction? {
        get { self[RefreshKey.self] }
        set { self[RefreshKey.self] = newValue }
    }
}

extension View {
    public func swipeActions<Actions: View>(
        edge: HorizontalEdge = .trailing, allowsFullSwipe: Bool = true, @ViewBuilder content: () -> Actions
    ) -> some View {
        SwipeActionsView(content: self, actions: content(), edge: edge, allowsFullSwipe: allowsFullSwipe)
    }

    public func refreshable(@_inheritActorContext action: @escaping @Sendable () async -> Void) -> some View {
        environment(\.refresh, RefreshAction(action: action))
    }
}

@MainActor
final class PreviewListState {
    enum Reveal: Equatable {
        case edge(HorizontalEdge)
        case all
    }

    var openRow: (id: UInt32, reveal: Reveal)?
    var refreshPull = PreviewRefreshPull()
    var refreshing = false

    func refresh(_ action: RefreshAction, in environment: EnvironmentValues) {
        guard !refreshing else { return }
        refreshing = true
        openRow = nil
        _ = withPreviewEnvironment(environment) {
            Task { @MainActor in
                await action()
                refreshing = false
            }
        }
    }
}
#endif
