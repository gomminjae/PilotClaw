#if os(WASI)
import protocol Combine.ObservableObject
import struct Foundation.CGRect
import PilotClawRuntime
import SwiftOpenUI
import class UIKit.UIScrollView
import class UIKit.UIView
import class UIKit.UIApplication
import class UIKit.UIViewController
import class UIKit.UIWindow

extension App {
    @MainActor @preconcurrency
    public static func main() {
        let app = Self()
        let adaptors = Mirror(reflecting: app).children.compactMap { $0.value as? any PreviewAppDelegateAdaptor }
        var startup: Result<Session, any Error>?
        Preview.open { viewport in
            let result = startup ?? Result {
                guard adaptors.count <= 1 else {
                    throw PreviewFailure("Use only one UIApplicationDelegateAdaptor in a SwiftUI App.")
                }
                let delegate = adaptors.first?.previewAppDelegate
                if let delegate {
                    UIApplication.shared.launchSwiftUI(delegate)
                }
                let scene = app.body
                guard let window = scene as? any PreviewWindow else {
                    throw PreviewFailure("PilotClaw requires a WindowGroup, found \(type(of: scene)).")
                }
                if let delegate {
                    try UIApplication.shared.connectSwiftUI(delegate, viewport: viewport)
                }
                return Session(root: window.previewRoot, title: window.previewTitle,
                               delegate: delegate as? any ObservableObject)
            }
            startup = result
            return try result.get().screen(viewport: viewport)
        }
    }
}

@MainActor
private protocol PreviewWindow {
    var previewRoot: any View { get }
    var previewTitle: String { get }
}

extension WindowGroup: PreviewWindow {
    fileprivate var previewRoot: any View { content }
    fileprivate var previewTitle: String { title }
}

@MainActor
final class Session {
    var root: any View
    let title: String
    let delegate: (any ObservableObject)?
    let lifecycle = PreviewLifecycle()
    let uiWindow = UIWindow()
    var storage: [ViewIdentity: [AnyStateStorage]] = [:]
    var controlIDs: [ViewIdentity: UInt32] = [:]
    private var listStates: [ViewIdentity: PreviewListState] = [:]
    private var animationValues: [ViewIdentity: AnimationValue] = [:]
    private var navigationStacks: [ViewIdentity: NavigationStackState] = [:]
    var uiViews: [ViewIdentity: any PreviewUIViewHost] = [:]
    private var scrollReaders: [ViewIdentity: PreviewScrollReader] = [:]
    private var activeModals: [ActiveModal] = []
    private var observation: PreviewObservation?

    init(root: any View, title: String, delegate: (any ObservableObject)?) {
        self.root = root
        self.title = title
        self.delegate = delegate
        uiWindow.rootViewController = UIViewController()
        uiWindow.isHidden = false
    }

    func screen(
        viewport: CGSize, enabled: Bool = true, environment: EnvironmentValues = EnvironmentValues()
    ) throws -> Screen {
        observation = nil
        let nextObservation = PreviewObservation()
        let animation = consumePendingAnimation()?.previewSpec
        uiWindow.frame = CGRect(origin: .zero, size: viewport)
        try uiWindow.prepareRootController()
        try mountUIKitViews()
        try uiWindow.flushControllerUpdates()
        var render = Render(previousStorage: storage, previousIDs: controlIDs, previousLists: listStates,
                            previousNavigationStacks: navigationStacks, previousUIViews: uiViews,
                            previousScrollReaders: scrollReaders,
                            previousAnimationValues: animationValues,
                            previousModals: Dictionary(uniqueKeysWithValues: activeModals.map { ($0.identity, $0.lifetime) }),
                            viewport: viewport, uiWindow: uiWindow, animatedScroll: animation != nil)
        let tree: Element
        let controls: [UInt32: Control]
        do {
            let root = try nextObservation.track {
                try withPreviewEnvironment(configure(environment, width: viewport.width)) {
                    let root = try render.render(root, at: .root, enabled: enabled)
                    return try render.presentModals(over: root, enabled: enabled)
                }
            }
            for (identity, view) in uiViews where render.uiViews[identity] == nil {
                uiViews.removeValue(forKey: identity)
                try view.dismantle()
            }
            try uiWindow.flushControllerUpdates()
            for (host, state) in render.scrollStates {
                state.enabled = host.view.isScrollEnabled
                state.position = host.view.previewScrollPosition
                state.request = host.requestID
            }
            (tree, controls) = try uiWindow.presentationSnapshot(over: root, controls: render.controls)
        } catch {
            for (identity, view) in render.uiViews where uiViews[identity] == nil { try? view.dismantle() }
            throw error
        }
        observation = nextObservation
        storage = render.storage
        controlIDs = render.ids
        listStates = render.lists
        animationValues = render.animationValues
        for (identity, stack) in navigationStacks where render.navigationStacks[identity] == nil {
            stack.activePage = nil
        }
        navigationStacks = render.navigationStacks
        uiViews = render.uiViews
        scrollReaders = render.scrollReaders
        let lifecycle = self.lifecycle
        let effects = render.lifecycleEffects
        let remaining = Set(render.activeModals.map(\.identity))
        let removed = activeModals.reversed().filter { !remaining.contains($0.identity) }
        for modal in removed { modal.lifetime.isActive = false }
        let dismissals = render.navigationUpdates.flatMap { $0.commit() } + removed.compactMap(\.onDismiss)
        activeModals = render.activeModals
        let pages = uiViews.isEmpty ? render.navigationPages : uiWindow.controllerPages(over: render.navigationPages)
        let overlay = pages == render.navigationPages ? render.presentationOverlay : nil
        return Screen(title: title, root: .safeAreaRoot(child: tree), controls: enabled ? controls : [:],
                      navigationPages: pages, presentationOverlay: overlay,
                      animation: animation ?? render.asyncImageAnimation,
                      needsLayoutFeedback: !uiViews.isEmpty || render.hasGeometryReaders) { published in
            lifecycle.update(effects, published: published)
            if !dismissals.isEmpty {
                Task { @MainActor in
                    for dismiss in dismissals { dismiss() }
                }
            }
        }
    }

    func measure(_ size: CGSize, environment: EnvironmentValues) throws -> CGSize {
        var render = Render(previousStorage: storage, previousIDs: controlIDs, previousLists: listStates,
                            previousNavigationStacks: navigationStacks, previousUIViews: uiViews,
                            previousScrollReaders: [:],
                            previousAnimationValues: [:], previousModals: [:], viewport: size,
                            uiWindow: uiWindow, measuring: true)
        defer {
            for (identity, view) in render.uiViews where uiViews[identity] == nil { try? view.dismantle() }
        }
        let root = try withPreviewEnvironment(configure(environment, width: size.width)) {
            let root = try render.render(root, at: .root, enabled: false)
            return try render.presentModals(over: root, enabled: false)
        }
        return try PreviewLayout.measure(root, in: size)
    }

    func disappear() {
        lifecycle.update([], published: false)
        for stack in navigationStacks.values { stack.activePage = nil }
        for view in uiViews.values { try? view.dismantle() }
        uiViews.removeAll()
        scrollReaders.removeAll()
    }

    private func configure(_ environment: EnvironmentValues, width: CGFloat) -> EnvironmentValues {
        var environment = environment.setting(
            \.colorScheme, to: PreviewPreferences.darkAppearance ? .dark : .light
        ).setting(\.horizontalSizeClass, to: width < 600 ? .compact : .regular)
        if let delegate { environment = environment.settingObject(delegate) }
        return environment
    }

    private func mountUIKitViews() throws {
        // A UIKit full-screen presentation detaches the root and omits it from layout feedback.
        guard !uiViews.isEmpty, let root = uiWindow.rootViewController?.view, root.window === uiWindow else { return }
        let hosts = Dictionary(uniqueKeysWithValues: uiViews.compactMap { identity, host in
            controlIDs[identity].map { ($0, host) }
        })
        let layouts = Preview.hostedViewLayouts
        let visible = Set(layouts.map(\.id))
        for (id, host) in hosts where !visible.contains(id) { try host.unmount() }

        var mounted: [UInt32: UIView] = [:]
        var siblings: [ObjectIdentifier: (parent: UIView, children: [UIView])] = [:]
        var moves: [UIViewController] = []
        for layout in layouts {
            guard let host = hosts[layout.id] else { continue }
            let parent = layout.parent.flatMap { mounted[$0] } ?? root
            let view = host.mount(in: parent, layout: layout, moves: &moves)
            mounted[layout.id] = view
            siblings[ObjectIdentifier(parent), default: (parent, [])].children.append(view)
        }
        for (parent, children) in siblings.values {
            let ids = Set(children.map(ObjectIdentifier.init))
            let ordered = parent.subviews.filter { ids.contains(ObjectIdentifier($0)) }
            if !ordered.elementsEqual(children, by: { $0 === $1 }) {
                for child in children { parent.addSubview(child) }
            }
        }
        for controller in moves { controller.didMove(toParent: controller.parent) }
    }
}

private extension Animation {
    var previewSpec: AnimationSpec? {
        guard duration.isFinite, duration > 0 else { return nil }
        let curve: AnimationSpec.Curve
        switch self.curve {
        case .linear: curve = .linear
        case .easeIn: curve = .easeIn
        case .easeOut: curve = .easeOut
        case .easeInOut: curve = .easeInOut
        case .spring: return nil
        }
        return AnimationSpec(curve: curve, duration: duration)
    }
}

@MainActor
protocol PreviewStack {
    var axis: String { get }
    var crossAlignment: String { get }
    var stackSpacing: Double? { get }
    var stackContent: any View { get }
}

extension VStack: PreviewStack {
    var stackContent: any View { content }
    var axis: String { "vertical" }
    var crossAlignment: String { alignment.previewAlignment }
    var stackSpacing: Double? { spacingInPoints.map { Double($0) } }
}

extension HStack: PreviewStack {
    var stackContent: any View { content }
    var axis: String { "horizontal" }
    var crossAlignment: String { alignment.previewAlignment }
    var stackSpacing: Double? { spacingInPoints.map { Double($0) } }
}

@MainActor
private protocol PreviewZStack {
    var stackAlignment: Alignment { get }
    var stackContent: any View { get }
}

extension ZStack: PreviewZStack {
    fileprivate var stackAlignment: Alignment { alignment }
    fileprivate var stackContent: any View { content }
}

extension VerticalAlignment {
    var previewAlignment: String {
        switch self {
        case .top: "start"
        case .center: "center"
        case .bottom: "end"
        }
    }
}

@MainActor
private protocol PreviewAspectRatio {
    var aspectContent: any View { get }
    var ratio: Double? { get }
    var contentMode: ContentMode { get }
}

extension AspectRatioView: PreviewAspectRatio {
    fileprivate var aspectContent: any View { content }
}

@MainActor
private protocol PreviewFrame {
    var previewContent: any View { get }
    var previewFrame: FrameSpec { get }
}

extension FrameView: PreviewFrame {
    fileprivate var previewContent: any View { content }
    fileprivate var previewFrame: FrameSpec {
        let isFlexible = minWidth != nil || maxWidth != nil || minHeight != nil || maxHeight != nil
        let (horizontal, vertical) = alignment.previewAxes
        return FrameSpec(
            horizontal: .init(fixed: isFlexible ? nil : width, minimum: minWidth,
                              ideal: isFlexible ? width : nil, maximum: maxWidth),
            vertical: .init(fixed: isFlexible ? nil : height, minimum: minHeight,
                            ideal: isFlexible ? height : nil, maximum: maxHeight),
            horizontalAlignment: horizontal, verticalAlignment: vertical
        )
    }
}

extension HorizontalAlignment {
    var previewAlignment: String {
        switch self {
        case .leading: "start"
        case .center: "center"
        case .trailing: "end"
        }
    }
}

private extension GridItem {
    var previewColumn: GridColumn {
        let axes = (alignment ?? .top).previewAxes
        switch size {
        case .fixed(let width):
            return GridColumn(kind: "fixed", minimum: width, maximum: width, spacing: spacing ?? 8,
                              horizontal: axes.horizontal, vertical: axes.vertical)
        case .flexible(let minimum, let maximum):
            return GridColumn(kind: "flexible", minimum: minimum, maximum: maximum, spacing: spacing ?? 8,
                              horizontal: axes.horizontal, vertical: axes.vertical)
        case .adaptive(let minimum, let maximum):
            return GridColumn(kind: "adaptive", minimum: minimum, maximum: maximum, spacing: spacing ?? 8,
                              horizontal: axes.horizontal, vertical: axes.vertical)
        }
    }
}

private extension Alignment {
    var previewAxes: (horizontal: String, vertical: String) {
        let horizontal: String
        let vertical: String
        switch self {
        case .topLeading: (horizontal, vertical) = ("start", "start")
        case .top: (horizontal, vertical) = ("center", "start")
        case .topTrailing: (horizontal, vertical) = ("end", "start")
        case .leading: (horizontal, vertical) = ("start", "center")
        case .center: (horizontal, vertical) = ("center", "center")
        case .trailing: (horizontal, vertical) = ("end", "center")
        case .bottomLeading: (horizontal, vertical) = ("start", "end")
        case .bottom: (horizontal, vertical) = ("center", "end")
        case .bottomTrailing: (horizontal, vertical) = ("end", "end")
        }
        return (horizontal, vertical)
    }
}

@MainActor
private protocol PreviewShape: View {
    var previewShape: ShapeSpec { get }
    var previewFill: Color? { get }
    var previewStroke: StrokeSpec? { get }
}

@MainActor
private protocol PreviewPrimitiveShape: Shape, PreviewShape {}

extension PreviewPrimitiveShape {
    fileprivate var previewFill: Color? { nil }
    fileprivate var previewStroke: StrokeSpec? { nil }
}

extension Rectangle: PreviewPrimitiveShape {
    fileprivate var previewShape: ShapeSpec { ShapeSpec() }
}

extension RoundedRectangle: PreviewPrimitiveShape {
    fileprivate var previewShape: ShapeSpec { ShapeSpec(radius: cornerRadius, continuous: style == .continuous) }
}

extension Circle: PreviewPrimitiveShape {
    fileprivate var previewShape: ShapeSpec { ShapeSpec(isCircle: true) }
}

extension Capsule: PreviewPrimitiveShape {
    fileprivate var previewShape: ShapeSpec { ShapeSpec(radius: .greatestFiniteMagnitude) }
}

@MainActor
private protocol PreviewContentShape {
    var shapedContent: any View { get }
    var interactionShape: ShapeSpec? { get }
}

private struct ContentShapeView<Content: View, Form: Shape>: View, PreviewContentShape {
    let content: Content
    let shape: Form

    var body: Never { fatalError("ContentShapeView is a primitive view.") }
    var shapedContent: any View { content }
    var interactionShape: ShapeSpec? { (shape as? any PreviewPrimitiveShape)?.previewShape }
}

extension View {
    public func contentShape<S: Shape>(_ shape: S, eoFill: Bool = false) -> some View {
        // The preview shapes are single contours with the same fill under either rule.
        ContentShapeView(content: self, shape: shape)
    }
}

extension FilledShape: PreviewShape where S: PreviewPrimitiveShape {
    fileprivate var previewShape: ShapeSpec { shape.previewShape }
    fileprivate var previewFill: Color? { color }
    fileprivate var previewStroke: StrokeSpec? { nil }
}

extension StrokedShape: PreviewShape where S: PreviewPrimitiveShape {
    fileprivate var previewShape: ShapeSpec { shape.previewShape }
    fileprivate var previewFill: Color? { color }
    fileprivate var previewStroke: StrokeSpec? {
        let cap: String
        switch style.lineCap {
        case .butt: cap = "butt"
        case .round: cap = "round"
        case .square: cap = "square"
        }
        let join: String
        switch style.lineJoin {
        case .miter: join = "miter"
        case .round: join = "round"
        case .bevel: join = "bevel"
        }
        return StrokeSpec(width: Double(style.lineWidth), inset: isBorder, cap: cap, join: join,
                          dash: style.dash.map { Double($0) }, phase: Double(style.dashPhase))
    }
}

@MainActor
private protocol PreviewClip {
    var previewContent: any View { get }
    var previewShape: ShapeSpec { get }
}

@MainActor
private protocol PreviewOpacity {
    var opacityContent: any View { get }
    var opacity: Double { get }
}

extension OpacityView: PreviewOpacity {
    fileprivate var opacityContent: any View { content }
}

extension ClipShapeView: PreviewClip where S: PreviewPrimitiveShape {
    fileprivate var previewContent: any View { content }
    fileprivate var previewShape: ShapeSpec { shape.previewShape }
}

extension ClippedView: PreviewClip {
    fileprivate var previewContent: any View { content }
    fileprivate var previewShape: ShapeSpec { ShapeSpec() }
}

extension CornerRadiusView: PreviewClip {
    fileprivate var previewContent: any View { content }
    fileprivate var previewShape: ShapeSpec { ShapeSpec(radius: radius, continuous: true) }
}

@MainActor
private protocol PreviewOffset {
    var contentToOffset: any View { get }
    var x: Double { get }
    var y: Double { get }
}

extension OffsetView: PreviewOffset {
    fileprivate var contentToOffset: any View { content }
}

@MainActor
private protocol PreviewLayer {
    var previewContent: any View { get }
    var previewDecoration: any View { get }
    var previewAlignment: Alignment { get }
    var previewIsFront: Bool { get }
}

extension BackgroundView: PreviewLayer {
    fileprivate var previewContent: any View { content }
    fileprivate var previewDecoration: any View { background }
    fileprivate var previewAlignment: Alignment { alignment }
    fileprivate var previewIsFront: Bool { false }
}

extension OverlayView: PreviewLayer {
    fileprivate var previewContent: any View { content }
    fileprivate var previewDecoration: any View { overlay }
    fileprivate var previewAlignment: Alignment { alignment }
    fileprivate var previewIsFront: Bool { true }
}

extension BorderView: PreviewLayer {
    fileprivate var previewContent: any View { content }
    fileprivate var previewDecoration: any View { Rectangle().strokeBorder(color, lineWidth: Double(width)) }
    fileprivate var previewAlignment: Alignment { .center }
    fileprivate var previewIsFront: Bool { true }
}

@MainActor
private protocol PreviewScroll {
    var axes: Axis { get }
    var scrollContent: any View { get }
}

extension ScrollView: PreviewScroll {
    fileprivate var scrollContent: any View { content }
}

@MainActor
private protocol PreviewList {
    var listContent: any View { get }
}

extension List: PreviewList {
    fileprivate var listContent: any View { content }
}

@MainActor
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

@MainActor
private protocol PreviewDisabled {
    var disabledContent: any View { get }
    var isDisabled: Bool { get }
}

@MainActor
private protocol PreviewExplicitIdentity {
    var identityContent: any View { get }
    var explicitIdentity: AnyHashable { get }
}

extension IdView: PreviewExplicitIdentity {
    fileprivate var identityContent: any View { content }
    fileprivate var explicitIdentity: AnyHashable { AnyHashable(id) }
}

@MainActor
private protocol PreviewTruncation {
    var truncationContent: any View { get }
    var tailTruncation: Bool { get }
}

extension TruncationModeView: PreviewTruncation {
    fileprivate var truncationContent: any View { content }
    fileprivate var tailTruncation: Bool { if case .tail = mode { true } else { false } }
}

extension DisabledView: PreviewDisabled {
    fileprivate var disabledContent: any View { content }
}

@MainActor
private protocol PreviewColorModifier {
    var previewContent: any View { get }
    var previewColor: Color { get }
}

@MainActor
private protocol PreviewForeground: PreviewColorModifier {}

extension ForegroundColorView: PreviewForeground {
    fileprivate var previewContent: any View { content }
    fileprivate var previewColor: Color { color }
}

extension BackgroundView: PreviewColorModifier where Background == Color {
    fileprivate var previewColor: Color { color }
}

private enum PreviewSystemSymbol: String {
    case chevronRight = "chevron.right"
    case heart
    case heartFill = "heart.fill"
    case unknown
}

private enum TextFieldSubmitAction {}

struct FontContext {
    var font: Font = .body
    var weight: Font.Weight?

    var spec: FontSpec { spec(for: font) }

    func spec(for font: Font) -> FontSpec {
        font.renderSpec(weight: weight, dynamicTypeSize: getCurrentEnvironment().dynamicTypeSize)
    }
}

@MainActor
private protocol PreviewFontModifier {
    var fontContent: any View { get }
    func fontContext(_ inherited: FontContext) -> FontContext
}

extension FontModifiedView: PreviewFontModifier {
    fileprivate var fontContent: any View { content }
    fileprivate func fontContext(_ inherited: FontContext) -> FontContext {
        FontContext(font: Font(font), weight: inherited.weight)
    }
}

extension PreviewFontView: PreviewFontModifier {
    fileprivate var fontContent: any View { content }
    fileprivate func fontContext(_ inherited: FontContext) -> FontContext {
        FontContext(font: font ?? .body, weight: inherited.weight)
    }
}

extension FontWeightView: PreviewFontModifier {
    fileprivate var fontContent: any View { content }
    fileprivate func fontContext(_ inherited: FontContext) -> FontContext {
        FontContext(font: inherited.font, weight: weight)
    }
}

extension BoldView: PreviewFontModifier {
    fileprivate var fontContent: any View { content }
    fileprivate func fontContext(_ inherited: FontContext) -> FontContext {
        FontContext(font: inherited.font, weight: .bold)
    }
}

@MainActor
private protocol PreviewButtonStyle {
    var styledContent: any View { get }
    var previewStyle: ButtonStyleType { get }
}

extension ButtonStyleModifier: PreviewButtonStyle {
    fileprivate var styledContent: any View { content }
    fileprivate var previewStyle: ButtonStyleType { style }
}

@MainActor
private protocol PreviewButton {
    var previewLabel: any View { get }
    var previewRole: ButtonRole? { get }
    func performPreviewAction()
}

extension Button: PreviewButton {
    fileprivate var previewLabel: any View { label }
    fileprivate var previewRole: ButtonRole? { role }
    fileprivate func performPreviewAction() { action() }
}

extension Color {
    var previewRGBA: [UInt8] {
        [red, green, blue, alpha].map { component in
            guard component.isFinite else { return 0 }
            return UInt8((min(max(component, 0), 1) * 255).rounded())
        }
    }
}

private extension Element {
    var formControlName: String? {
        switch self {
        case let .text(_, label, _, _, _, _):
            return label.isEmpty ? nil : label
        case let .image(_, _, _, _, _, _, _, label):
            return label
        case let .stack(_, _, _, children), let .zStack(_, _, children):
            let labels = children.compactMap(\.formControlName)
            return labels.isEmpty ? nil : labels.joined(separator: " ")
        case let .accessibility(_, .label(value), _):
            return value
        case let .accessibility(_, _, child), let .foreground(_, child), let .background(_, _, child),
             let .padding(_, _, _, _, child), let .frame(_, child), let .fixedSize(_, _, child):
            return child.formControlName
        default:
            return nil
        }
    }
}

private struct UnsupportedView: Error, CustomStringConvertible {
    let name: String
    var description: String { "Unsupported SwiftUI view: \(name)." }
}

@MainActor
private final class ModalLifetime {
    var isActive = true
    var detent: PresentationDetent?
}

private struct ActiveModal {
    let identity: ViewIdentity
    let lifetime: ModalLifetime
    let onDismiss: (@MainActor () -> Void)?
}

private struct PendingModal {
    let modal: ActiveModal
    let kind: ModalKind
    let presentation: ModalPresentation
    let environment: EnvironmentValues
    let typography: FontContext
    let overlay: PreviewOverlayStyle?
    let anchor: UInt32?
}

@MainActor
private final class PresentationActions {
    let dismiss: () -> Void
    var count = 0
    var hasCancel = false
    var cancel: (@MainActor () -> Void)?
    var cancelID: UInt32?

    init(dismiss: @escaping () -> Void) { self.dismiss = dismiss }
}

private struct AnimationValue {
    let value: Any
    let revision: UInt32
}

@MainActor
private struct RowAction {
    let button: any PreviewButton
    let enabled: Bool
    let environment: EnvironmentValues

    func perform() {
        guard enabled else { return }
        withPreviewEnvironment(environment) { button.performPreviewAction() }
    }
}

private struct RowActionGroup {
    let edge: HorizontalEdge
    let allowsFullSwipe: Bool
    let actions: [RowAction]
}

@MainActor
private final class ListRows {
    let id: UInt32
    let state: PreviewListState
    var hasActions = false
    var openRowRendered = false

    init(id: UInt32, state: PreviewListState) {
        self.id = id
        self.state = state
    }
}

@MainActor
private final class RowActions {
    var groups: [RowActionGroup] = []
}

@MainActor
private protocol PreviewCustomModifier {
    var previewModifierState: Any { get }
    var previewModifiedBody: any View { get }
}

extension ModifiedContent: PreviewCustomModifier {
    fileprivate var previewModifierState: Any { modifier }
    @MainActor fileprivate var previewModifiedBody: any View { body }
}

@MainActor
private protocol PreviewModifierInput {
    var previewInput: AnyView { get }
}

extension _ViewModifierContent: PreviewModifierInput {
    fileprivate var previewInput: AnyView { wrapped }
}

@MainActor
private struct Render {
    let previousStorage: [ViewIdentity: [AnyStateStorage]]
    let previousIDs: [ViewIdentity: UInt32]
    let previousLists: [ViewIdentity: PreviewListState]
    let previousNavigationStacks: [ViewIdentity: NavigationStackState]
    let previousUIViews: [ViewIdentity: any PreviewUIViewHost]
    let previousScrollReaders: [ViewIdentity: PreviewScrollReader]
    let previousAnimationValues: [ViewIdentity: AnimationValue]
    let previousModals: [ViewIdentity: ModalLifetime]
    let viewport: CGSize
    let uiWindow: UIWindow
    var measuring = false
    var animatedScroll = false
    var uiViews: [ViewIdentity: any PreviewUIViewHost] = [:]
    var scrollStates: [(PreviewScrollView, HostedScrollState)] = []
    var scrollReaders: [ViewIdentity: PreviewScrollReader] = [:]
    private var activeScrollReaders: [PreviewScrollReader] = []
    private var pendingScrollBinding: PreviewScrollBinding?
    private var scrollTargets: PreviewScrollTargets?
    // The outermost enabled modifier designates the first layout under it.
    private var scrollTargetLayout: Bool?
    private enum ScrollTargetIdentity {}
    var hasGeometryReaders = false
    var storage: [ViewIdentity: [AnyStateStorage]] = [:]
    var ids: [ViewIdentity: UInt32] = [:]
    var lists: [ViewIdentity: PreviewListState] = [:]
    private var rowActions: RowActions?
    var animationValues: [ViewIdentity: AnimationValue] = [:]
    var controls: [UInt32: Control] = [:]
    private var focusBinding: PreviewFocusBinding? = nil
    var gesturesEnabled = true
    var asyncImageAnimation: AnimationSpec?
    var navigation: NavigationContext?
    var navigationStacks: [ViewIdentity: NavigationStackState] = [:]
    var navigationUpdates: [NavigationContext] = []
    var navigationPages: [UInt32]?
    private var pendingChrome: [NavigationChrome] = []
    private var splitSelection: SplitSelection?
    var lifecycleEffects: [(ViewPath, Any.Type, PreviewLifecycleEffect)] = []
    var activeModals: [ActiveModal] = []
    var presentationOverlay: PresentationOverlay?
    private var presentationActions: PresentationActions?
    private var pendingModal: PendingModal? = nil
    private var hasModalModifier = false
    private var sheetOptions: SheetOptions?

    mutating func render<V: View>(_ view: V, at path: ViewPath, enabled: Bool, typography: FontContext = FontContext()) throws -> Element {
        guard path.components.count < 64 else {
            throw UnsupportedView(name: "view tree exceeds 64 levels")
        }
        let identity = ViewIdentity(path: path, type: V.self)
        let childPath = path.appending(.child(0))

        switch view {
        case let modifier as any PreviewFocusModifier:
            let inherited = focusBinding
            focusBinding = modifier.previewFocusBinding
            defer { focusBinding = inherited }
            return try render(modifier.focusContent, at: childPath, enabled: enabled, typography: typography)
        case let representable as any UIViewRepresentable:
            restoreState(of: view, identity: identity)
            return try renderUIView(representable, identity: identity, enabled: enabled)
        case let representable as any UIViewControllerRepresentable:
            restoreState(of: view, identity: identity)
            return try renderUIViewController(representable, identity: identity, enabled: enabled)
        case let aspect as any PreviewAspectRatio:
            let child = try render(aspect.aspectContent, at: childPath, enabled: enabled, typography: typography)
            return .aspectRatio(ratio: aspect.ratio, contentMode: aspect.contentMode == .fit ? "fit" : "fill",
                                child: child)
        case let shape as any PreviewShape:
            return .shape(id: id(for: identity), spec: shape.previewShape,
                          rgba: shape.previewFill?.previewRGBA, stroke: shape.previewStroke)
        case let surface as any PreviewSurface:
            let child = try render(surface.surfaceContent, at: childPath, enabled: enabled, typography: typography)
            guard let style = surface.surfaceStyle else { return child }
            let shape = (surface.surfaceShape as? any PreviewPrimitiveShape)?.previewShape ?? ShapeSpec()
            return .surface(id: id(for: identity), shape: shape, style: style,
                            edges: surface.surfaceEdges.previewEdgeNames, child: child)
        case let modifier as any PreviewContentShape:
            guard let spec = modifier.interactionShape else {
                throw UnsupportedView(name: "contentShape requires Rectangle, Circle, or RoundedRectangle")
            }
            let child = try render(modifier.shapedContent, at: childPath, enabled: enabled, typography: typography)
            return .contentShape(id: id(for: identity), spec: spec, child: child)
        case let clip as any PreviewClip:
            let id = id(for: identity)
            let child = try render(clip.previewContent, at: childPath, enabled: enabled, typography: typography)
            return .clip(id: id, spec: clip.previewShape, affectsHitTesting: false, child: child)
        case let modifier as any PreviewOpacity:
            let id = id(for: identity)
            let child = try render(modifier.opacityContent, at: childPath, enabled: enabled, typography: typography)
            let value = modifier.opacity.isNaN ? 0 : min(max(modifier.opacity, 0), 1)
            return .opacity(id: id, value: value, child: child)
        case let offset as any PreviewOffset:
            let child = try render(offset.contentToOffset, at: childPath, enabled: enabled, typography: typography)
            return .offset(x: offset.x, y: offset.y, child: child)
        case let modifier as any PreviewTransition:
            let content = modifier.transitionContent
            let transitionPath = (content as? any PreviewExplicitIdentity).map {
                path.appending(.element($0.explicitIdentity))
            } ?? path
            // Transition keys outlive the view's state and control IDs during removal.
            let identity = ViewIdentity(path: transitionPath, type: V.self)
            var secondary = Hasher()
            secondary.combine(1)
            secondary.combine(identity)
            let key = "\(identity.hashValue):\(secondary.finalize())"
            let spec = modifier.transition.previewSpec(in: getCurrentEnvironment().layoutDirection)
            let child = try render(content, at: childPath, enabled: enabled, typography: typography)
            return .transition(id: key, spec: spec, child: child)
        case let modifier as any PreviewAnimationScope:
            let previous = previousAnimationValues[identity]
            let revision = previous.map { modifier.matches($0.value) ? $0.revision : $0.revision &+ 1 } ?? 0
            animationValues[identity] = AnimationValue(value: modifier.observedValue, revision: revision)
            let child = try render(modifier.animationContent, at: childPath, enabled: enabled, typography: typography)
            return .animationScope(id: id(for: identity), revision: revision,
                                   animation: modifier.animation?.previewSpec, child: child)
        case let modifier as any PreviewUnconditionalAnimation:
            let child = try render(modifier.animationContent, at: childPath, enabled: enabled, typography: typography)
            return .animationScope(id: id(for: identity), revision: nil,
                                   animation: modifier.animation?.previewSpec, child: child)
        case let drawing as CanvasDrawing:
            return .canvas(id: id(for: identity), width: Double(drawing.size.width), height: Double(drawing.size.height),
                           commands: drawing.commands())
        case let color as Color:
            return .color(id: id(for: identity), rgba: color.previewRGBA)
        case let image as any PreviewAsyncImage:
            let (content, animation) = image.previewContent()
            asyncImageAnimation = asyncImageAnimation ?? animation?.previewSpec
            return try render(content, at: childPath, enabled: enabled, typography: typography)
        case let image as Image:
            return try renderImage(image, id: id(for: identity), fontSize: typography.spec.size)
        case let label as Label:
            guard let name = label.systemImage else { throw UnsupportedView(name: "Label with a named image") }
            return try render(HStack(spacing: 8) {
                Image(systemName: name)
                Text(label.title)
            }, at: childPath, enabled: enabled, typography: typography)
        case let progress as PreviewProgress:
            return try renderProgress(progress, identity: identity, path: path, enabled: enabled, typography: typography)
        case let form as any PreviewForm:
            let children = try renderStackChildren(form.formContent, at: childPath, enabled: enabled, typography: typography)
            let stack = Element.stack(axis: "vertical", alignment: "start", spacing: 20, children: children)
            let content = Element.frame(spec: formWidth, child: stack)
            return .scroll(id: id(for: identity), axis: "vertical",
                           child: .padding(top: 20, bottom: 20, leading: 16, trailing: 16, child: content))
        case let section as any PreviewSection:
            return try renderSection(section, at: path, enabled: enabled, typography: typography)
        case let slider as any PreviewSlider:
            return try renderSlider(slider, identity: identity, enabled: enabled, typography: typography)
        case let stepper as any PreviewStepper:
            return try renderStepper(stepper, at: path, enabled: enabled, typography: typography)
        case let picker as any PreviewPickerInput:
            return try renderPicker(picker, identity: identity, enabled: enabled, typography: typography)
        case let text as Text:
            return .text(id: id(for: identity), label: text.content, font: typography.spec,
                         layout: TextLayoutSpec(lineLimit: getCurrentEnvironment().lineLimit))
        case let text as ConcatenatedText:
            let spans = text.fragments.map { fragment in
                TextSpan(text: fragment.text, font: fragment.font.map(typography.spec(for:)))
            }
            return .text(id: id(for: identity), label: text.fragments.map(\.text).joined(), font: typography.spec,
                         layout: TextLayoutSpec(lineLimit: getCurrentEnvironment().lineLimit), spans: spans)
        case let fixed as any PreviewFixedSize:
            let child = try render(fixed.fixedContent, at: childPath, enabled: enabled, typography: typography)
            return .fixedSize(horizontal: fixed.horizontal, vertical: fixed.vertical, child: child)
        case let style as any PreviewFontModifier:
            return try render(style.fontContent, at: childPath, enabled: enabled,
                              typography: style.fontContext(typography))
        case let source as any PreviewDraggable:
            let child = try render(source.dragContent, at: childPath, enabled: enabled, typography: typography)
            guard enabled, !measuring else { return child }
            let id = id(for: identity)
            let environment = getCurrentEnvironment()
            controls[id] = .gesture { event in
                Preview.receiveLocalDrop(event, source: id) {
                    withPreviewEnvironment(environment) { source.dragValue() }
                }
            }
            let lift = GestureSpec.longPress(minimumDuration: 0.35, maximumDistance: 10,
                                             reportsPressing: true, reportsMovement: true, dropGroup: 0)
            return .gesture(id: id, spec: lift, priority: .high, child: child)
        case let target as any PreviewDropDestination:
            let child = try render(target.dropContent, at: childPath, enabled: enabled, typography: typography)
            guard enabled, !measuring else { return child }
            let id = id(for: identity)
            let environment = getCurrentEnvironment()
            controls[id] = .drop(target.acceptsDrop, { targeted in
                withPreviewEnvironment(environment) { target.dropTargetChanged(targeted) }
            }, { value, point in
                withPreviewEnvironment(environment) { target.performDrop(value, at: point) }
            })
            return .gesture(id: id, spec: .dropTarget(group: 0), priority: .passive, child: child)
        case let modifier as any PreviewCustomModifier:
            restoreState(of: modifier.previewModifierState, identity: identity)
            return try render(modifier.previewModifiedBody, at: childPath, enabled: enabled, typography: typography)
        case let input as any PreviewModifierInput:
            return try render(input.previewInput, at: childPath, enabled: enabled, typography: typography)
        case let anyView as AnyView:
            return try render(anyView.wrapped, at: childPath, enabled: enabled, typography: typography)
        case let modifier as any PreviewExplicitIdentity:
            let key = modifier.explicitIdentity
            let content = try render(modifier.identityContent, at: childPath.appending(.element(key)),
                                     enabled: enabled, typography: typography)
            return markScrollTarget(content, key: key, at: path.appending(.explicit(key)), forBinding: false)
        case let reader as any PreviewScrollReaderContent:
            let scope = previousScrollReaders[identity] ?? PreviewScrollReader()
            scrollReaders[identity] = scope
            activeScrollReaders.append(scope)
            defer {
                activeScrollReaders.removeLast()
                scope.scrollViews.removeAll()
            }
            let content = try render(reader.content(using: scope.proxy), at: childPath, enabled: enabled, typography: typography)
            if !measuring { scope.resolveRequests() }
            return content
        case let modifier as any PreviewScrollPositionModifier:
            let inherited = pendingScrollBinding
            pendingScrollBinding = modifier.scrollBinding
            defer { pendingScrollBinding = inherited }
            return try render(modifier.scrollContent, at: childPath, enabled: enabled, typography: typography)
        case let modifier as any PreviewScrollTargetLayout:
            let inherited = scrollTargetLayout
            if modifier.isEnabled, inherited == nil { scrollTargetLayout = true }
            defer { scrollTargetLayout = inherited }
            return try render(modifier.targetLayoutContent, at: childPath, enabled: enabled, typography: typography)
        case let modifier as any PreviewTruncation:
            guard modifier.tailTruncation else { throw UnsupportedView(name: "head and middle text truncation") }
            return try render(modifier.truncationContent, at: childPath, enabled: enabled, typography: typography)
        case let modifier as any PreviewHitTesting:
            let child = try render(modifier.hitTestingContent, at: childPath, enabled: enabled, typography: typography)
            return modifier.hitTestingAllowed ? child : .hitTestingDisabled(child: child)
        case let modifier as any PreviewModal:
            hasModalModifier = true
            var anchor: UInt32?
            if pendingModal == nil, let presentation = modifier.presentation() {
                if modifier.overlay?.attachment != nil { anchor = id(for: identity) }
                enqueueModal(presentation, kind: modifier.modalKind, at: path, presenter: V.self, typography: typography,
                             onDismiss: modifier.onDismiss, overlay: modifier.overlay, anchor: anchor)
            }
            let child = try render(modifier.presentingContent, at: childPath, enabled: enabled, typography: typography)
            return anchor.map { .presentationAnchor(id: $0, child: child) } ?? child
        case let menu as any PreviewMenu:
            return try render(menu.previewTrigger, at: childPath, enabled: enabled, typography: typography)
        case let trigger as PreviewMenuTrigger:
            restoreState(of: trigger, identity: identity)
            return try renderMenuTrigger(trigger, at: identity, enabled: enabled, typography: typography)
        case let dialog as PreviewDialogContent:
            return try renderDialog(dialog, at: path, enabled: enabled, typography: typography)
        case let modifier as any PreviewSheetOption:
            sheetOptions?.collect(modifier.sheetOption)
            return try render(modifier.sheetContent, at: childPath, enabled: enabled, typography: typography)
        case let modifier as any PreviewGestureModifier:
            return try renderGesture(modifier, identity: identity, childPath: childPath,
                                     enabled: enabled, typography: typography)
        case let modifier as any PreviewSwipeActions:
            if let rowActions, enabled, !measuring,
               !rowActions.groups.contains(where: { $0.edge == modifier.edge }) {
                let actions = collectRowActions(modifier.actionContent, enabled: enabled, environment: getCurrentEnvironment())
                if !actions.isEmpty {
                    rowActions.groups.append(RowActionGroup(edge: modifier.edge,
                                                            allowsFullSwipe: modifier.allowsFullSwipe, actions: actions))
                }
            }
            return try render(modifier.rowContent, at: childPath, enabled: enabled, typography: typography)
        case let modifier as any PreviewChangeModifier:
            let environment = getCurrentEnvironment()
            let change = modifier.change
            lifecycleEffects.append((path, V.self, .change(change, environment)))
            return try render(modifier.changeContent, at: childPath, enabled: enabled, typography: typography)
        case let modifier as any PreviewReceiveModifier:
            lifecycleEffects.append((path, V.self, .receive(modifier.request(in: getCurrentEnvironment()))))
            return try render(modifier.subscribedContent, at: childPath, enabled: enabled, typography: typography)
        case let modifier as any PreviewEnvironmentModifier:
            let environment = modifier.applying(to: getCurrentEnvironment())
            return try withPreviewEnvironment(environment) {
                try render(modifier.environmentContent, at: childPath, enabled: enabled, typography: typography)
            }
        case let modifier as any PreviewAccessibilityModifier:
            let child = try render(modifier.accessibilityContent, at: childPath, enabled: enabled, typography: typography)
            return .accessibility(id: id(for: identity), modifier: modifier.accessibilityModifier, child: child)
        case let modifier as any PreviewAccessibilityHidden:
            let child = try render(modifier.accessibilityContent, at: childPath, enabled: enabled, typography: typography)
            return modifier.accessibilityIsHidden ? .accessibilityHidden(child: child) : child
        case let modifier as any PreviewAppearanceModifier:
            let environment = getCurrentEnvironment()
            let effect: PreviewLifecycleEffect
            switch modifier.appearanceEffect {
            case .appear(let action):
                effect = .appear { withPreviewEnvironment(environment, action) }
            case .disappear(let action):
                effect = .disappear { withPreviewEnvironment(environment, action) }
            case .task(let request):
                effect = .task(request)
            case .change(let change, _):
                effect = .change(change, environment)
            case .receive(let request):
                effect = .receive(request)
            }
            lifecycleEffects.append((path, V.self, effect))
            return try render(modifier.appearanceContent, at: childPath, enabled: enabled, typography: typography)
        case let tabs as any PreviewTabs:
            restoreState(of: view, identity: identity)
            return try renderTabs(tabs, at: childPath, enabled: enabled, typography: typography)
        case let split as any PreviewNavigationSplit:
            return try renderSplitNavigation(split, at: identity, enabled: enabled, typography: typography)
        case let stack as any PreviewNavigationStack:
            let chrome = takeNavigationChrome()
            return try renderNavigation(stack.navigationRoot, binding: stack.navigationBinding, identity: identity,
                                        enabled: enabled, typography: typography, chrome: chrome)
        case let modifier as any PreviewNavigationChrome:
            let chrome = NavigationChrome(modifier, path: path, enabled: enabled, typography: typography)
            pendingChrome.append(chrome)
            defer { pendingChrome.removeLast() }
            let content = try render(modifier.chromeContent, at: childPath, enabled: enabled, typography: typography)
            if !chrome.consumed { navigation?.bar.chrome.append(chrome) }
            return content
        case let destination as any PreviewBoundNavigationDestination:
            if let navigation, let presentation = destination.presentation(source: id(for: identity)) {
                navigation.register(presentation)
            }
            return try render(destination.navigationContent, at: childPath, enabled: enabled, typography: typography)
        case let destination as any PreviewNavigationDestination:
            if let navigation, navigation.destinations[destination.navigationType] == nil {
                let environment = getCurrentEnvironment()
                navigation.destinations[destination.navigationType] = { value in
                    withPreviewEnvironment(environment) { destination.destinationView(for: value) }
                }
            }
            return try render(destination.navigationContent, at: childPath, enabled: enabled, typography: typography)
        case let titled as any PreviewNavigationTitle:
            navigation?.bar.title = titled.navigationTitle
            return try render(titled.titledContent, at: childPath, enabled: enabled, typography: typography)
        case let modifier as any PreviewNavigationBar:
            if let navigation { modifier.update(&navigation.bar) }
            return try render(modifier.barContent, at: childPath, enabled: enabled, typography: typography)
        case let rows as SplitSelectionRows:
            let previous = splitSelection
            splitSelection = rows.selection
            defer { splitSelection = previous }
            let children = try renderStackChildren(rows.content, at: childPath, enabled: enabled, typography: typography)
            return .stack(axis: "vertical", alignment: "start", spacing: 2, children: children)
        case let tag as any AnyTagView:
            if let selection = splitSelection, selection.contains(tag.anyTagValue),
               !(tag.anyTagContent is any PreviewNavigationLink) {
                return try renderSelectionRow(tag.anyTagContent, value: tag.anyTagValue, selection: selection,
                                              id: id(for: identity), at: childPath, enabled: enabled, typography: typography)
            }
            return try render(tag.anyTagContent, at: childPath, enabled: enabled, typography: typography)
        case let link as any PreviewNavigationLink:
            let control = id(for: identity)
            if let selection = splitSelection, let value = link.navigationValue, selection.contains(value) {
                return try renderSelectionRow(link.navigationLabel, value: value, selection: selection,
                                              id: control, at: childPath, enabled: enabled, typography: typography)
            }
            guard let navigation else {
                throw UnsupportedView(name: "NavigationLink requires a NavigationStack")
            }
            let action = navigation.linkAction(source: control, value: link.navigationValue,
                                               makeView: link.navigationDestinationView)
            if enabled { registerTap(control, action: action) }
            return try renderButton(link.navigationLabel, id: control, at: childPath, enabled: enabled,
                                    typography: typography, style: .plain)
        case let modifier as any PreviewButtonStyle:
            let environment = getCurrentEnvironment().setting(\.buttonStyle, to: modifier.previewStyle)
            return try withPreviewEnvironment(environment) {
                try render(modifier.styledContent, at: childPath, enabled: enabled, typography: typography)
            }
        case let button as any PreviewButton:
            let id = id(for: identity)
            let actions = presentationActions
            actions?.count += 1
            let perform: @MainActor () -> Void = {
                actions?.dismiss()
                button.performPreviewAction()
            }
            if button.previewRole == .cancel, let actions {
                actions.hasCancel = true
                if enabled, actions.cancel == nil {
                    let environment = getCurrentEnvironment()
                    actions.cancel = { withPreviewEnvironment(environment, perform) }
                    actions.cancelID = id
                }
            }
            if enabled { registerTap(id, action: perform) }
            if actions != nil {
                return try renderPresentationButton(button, id: id, at: childPath, enabled: enabled, typography: typography)
            }
            return try renderButton(button.previewLabel, id: id, at: childPath, enabled: enabled,
                                    typography: typography, style: getCurrentEnvironment().buttonStyle)
        case let style as any PreviewColorModifier:
            let child = try render(style.previewContent, at: childPath, enabled: enabled, typography: typography)
            let rgba = style.previewColor.previewRGBA
            if style is any PreviewForeground {
                return .foreground(rgba: rgba, child: child)
            }
            return .background(id: id(for: identity), rgba: rgba, child: child)
        case let layer as any PreviewLayer:
            let (horizontal, vertical) = layer.previewAlignment.previewAxes
            let child = try render(layer.previewContent, at: childPath, enabled: enabled, typography: typography)
            let decoration = try render(layer.previewDecoration, at: path.appending(.child(1)), enabled: enabled, typography: typography)
            return .layer(front: layer.previewIsFront, horizontal: horizontal, vertical: vertical,
                          child: child, decoration: decoration)
        case let frame as any PreviewFrame:
            return try .frame(spec: frame.previewFrame, child: render(frame.previewContent, at: childPath, enabled: enabled, typography: typography))
        case let modifier as any PreviewIgnoresSafeArea:
            return try .ignoresSafeArea(
                container: modifier.previewRegions.contains(.container),
                keyboard: modifier.previewRegions.contains(.keyboard),
                edges: modifier.previewEdges,
                child: render(modifier.previewContent, at: childPath, enabled: enabled, typography: typography)
            )
        case let modifier as any PreviewSafeAreaInset:
            return try .safeAreaInset(
                edge: modifier.previewEdge, alignment: modifier.previewAlignment, spacing: modifier.previewSpacing,
                child: render(modifier.previewContent, at: childPath, enabled: enabled, typography: typography),
                inset: render(modifier.previewInset, at: path.appending(.child(1)), enabled: enabled, typography: typography)
            )
        case let reader as any PreviewGeometryReader:
            hasGeometryReaders = true
            let id = id(for: identity)
            // The reader reserves its own space before its builder can run.
            guard let geometry = Preview.geometry(id) else {
                return .geometryReader(id: id, children: [])
            }
            let insets = geometry.safeAreaInsets
            let safeAreaInsets = getCurrentEnvironment().explicitSafeAreaInsets
                ?? EdgeInsets(top: insets.top, leading: insets.leading, bottom: insets.bottom, trailing: insets.trailing)
            let proxy = GeometryProxy(frame: geometry.rect, safeAreaInsets: safeAreaInsets)
            let content = reader.previewContent(in: proxy)
            let children = try renderStackChildren(content, at: path, enabled: enabled, typography: typography)
            return .geometryReader(id: id, children: children)
        case let spacer as Spacer:
            return .spacer(minLength: spacer.minLength)
        case is SwiftOpenUI.Divider:
            let environment = getCurrentEnvironment()
            // iOS uses the translucent separator color in each appearance.
            let rgba: [UInt8] = environment.colorScheme == .dark ? [84, 84, 88, 153] : [60, 60, 67, 74]
            return .divider(id: id(for: identity), thickness: 1 / Double(environment.displayScale), rgba: rgba)
        case let toggle as Toggle:
            let id = id(for: identity)
            if enabled { registerTap(id) { toggle.isOn.wrappedValue.toggle() } }
            return .toggle(id: id, label: toggle.label, checked: toggle.isOn.wrappedValue, enabled: enabled, font: typography.spec)
        case let field as TextField:
            return renderTextField(field.title, text: field.text, identity: identity,
                                   enabled: enabled, typography: typography)
        case let field as SecureField:
            return renderTextField(field.placeholder, text: field.text, identity: identity,
                                   enabled: enabled, typography: typography, secure: true)
        case let editor as TextEditor:
            let id = id(for: identity)
            if enabled { registerEdit(id) { editor.text.wrappedValue = $0 } }
            return .textEditor(id: id, value: editor.text.wrappedValue, enabled: enabled,
                               inputFocus: inputFocus(at: path, enabled: enabled))
        case let picker as Picker:
            return renderPicker(picker, identity: identity, enabled: enabled, typography: typography)
        case let wrapper as any PreviewDisabled:
            return try render(wrapper.disabledContent, at: childPath, enabled: enabled && !wrapper.isDisabled, typography: typography)
        case let padding as any PreviewPadding:
            return try .padding(
                top: padding.top, bottom: padding.bottom, leading: padding.leading,
                trailing: padding.trailing, child: render(padding.paddedContent, at: childPath, enabled: enabled, typography: typography)
            )
        case let stack as any PreviewStack:
            let children = try renderStackChildren(stack.stackContent, at: path, enabled: enabled, typography: typography)
            return .stack(axis: stack.axis, alignment: stack.crossAlignment,
                          spacing: stack.stackSpacing, children: children)
        case let stack as any PreviewLazyStack:
            guard stack.scrollPins.isEmpty else {
                throw UnsupportedView(name: "lazy stacks with pinned sections")
            }
            let children = try renderChildren(stack.scrollRows, at: path, enabled: enabled, typography: typography)
            return .stack(axis: stack.scrollAxis, alignment: stack.scrollAlignment,
                          spacing: stack.scrollSpacing, children: children)
        case let stack as any PreviewZStack:
            let children = try renderStackChildren(stack.stackContent, at: path, enabled: enabled, typography: typography)
            let (horizontal, vertical) = stack.stackAlignment.previewAxes
            return .zStack(horizontal: horizontal, vertical: vertical, children: children)
        case let grid as any PreviewGrid:
            guard grid.gridPins.isEmpty else {
                throw UnsupportedView(name: "LazyVGrid with pinned sections")
            }
            let children = try renderChildren(grid.gridRows, at: path, enabled: enabled, typography: typography)
            return .grid(columns: grid.gridColumns.map(\.previewColumn), alignment: grid.gridAlignment.previewAlignment,
                         spacing: grid.gridSpacing, children: children)
        case let list as any PreviewList:
            return try renderList(list, identity: identity, enabled: enabled, typography: typography)
        case let scroll as any PreviewScroll:
            let axis: String
            switch scroll.axes {
            case .horizontal: axis = "horizontal"
            case .vertical: axis = "vertical"
            case [.horizontal, .vertical]: axis = "both"
            default: axis = "none"
            }
            let id = id(for: identity)
            let inheritedTargets = scrollTargets
            let inheritedLayout = scrollTargetLayout
            let binding = pendingScrollBinding
            defer {
                scrollTargets = inheritedTargets
                scrollTargetLayout = inheritedLayout
                pendingScrollBinding = binding
            }
            scrollTargets = nil
            scrollTargetLayout = nil
            pendingScrollBinding = nil
            let existing = measuring ? nil : previousUIViews[identity] as? PreviewScrollView
            let host = existing ?? PreviewScrollView(id: id)
            uiViews[identity] = host
            let view = host.view
            host.axes = scroll.axes
            let environment = getCurrentEnvironment()
            view.previewAllowsScrolling = enabled && environment.isScrollEnabled && axis != "none"
            let snapshot = HostedScrollState(enabled: view.isScrollEnabled, position: view.previewScrollPosition)
            scrollStates.append((host, snapshot))
            controls[id] = .scroll { [weak host] revision, offset, finished in
                guard let host, host.view.window != nil else { return false }
                return withPreviewEnvironment(environment) {
                    host.recordOffset(offset, revision: revision, finished: finished)
                }
            }
            if binding != nil || !activeScrollReaders.isEmpty {
                let targets = PreviewScrollTargets(host: host, hasReader: !activeScrollReaders.isEmpty)
                scrollTargets = targets
                for reader in activeScrollReaders { reader.scrollViews.append(targets) }
            }
            let content = try render(scroll.scrollContent, at: childPath, enabled: enabled, typography: typography)
            if !measuring {
                host.updateBinding(binding, targets: scrollTargets?.bindingTargets ?? [:], animated: animatedScroll)
            }
            return .scroll(id: id, axis: axis, hosted: snapshot, child: content)
        case is any TransparentMultiChildView, is EmptyView:
            let children = try renderChildren(identifiedChildren(of: view), at: path, enabled: enabled, typography: typography)
            return .stack(axis: "vertical", alignment: "center", spacing: 8, children: children)
        default:
            guard V.Body.self != Never.self else {
                throw UnsupportedView(name: String(describing: V.self))
            }
            restoreState(of: view, identity: identity)
            return try render(view.body, at: childPath, enabled: enabled, typography: typography)
        }
    }

    private var formWidth: FrameSpec {
        FrameSpec(horizontal: FrameDimension(minimum: 0, maximum: .infinity), vertical: FrameDimension(),
                  horizontalAlignment: "start", verticalAlignment: "center")
    }

    private mutating func renderSection(
        _ section: any PreviewSection, at path: ViewPath, enabled: Bool, typography: FontContext
    ) throws -> Element {
        let rows = try renderStackChildren(section.sectionContent, at: path.appending(.child(1)),
                                           enabled: enabled, typography: typography)
        let stack = Element.stack(axis: "vertical", alignment: "start", spacing: 10, children: rows)
        let content = Element.padding(top: 12, bottom: 12, leading: 12, trailing: 12,
                                      child: .frame(spec: formWidth, child: stack))
        let fill = id(for: ViewIdentity(path: path.appending(.child(3)), type: Color.self))
        let panel = Element.clip(spec: ShapeSpec(radius: 10),
                                 child: .background(id: fill, rgba: [48, 58, 76, 255], child: content))
        var children: [Element] = []
        if let header = section.sectionHeader {
            let headerPath = path.appending(.child(0))
            let label = try render(header, at: headerPath, enabled: enabled, typography: typography)
            let heading = id(for: ViewIdentity(path: headerPath, type: PreviewSection.self))
            children.append(.accessibility(id: heading, modifier: .traits(adding: AccessibilityTraits.isHeader.rawValue, removing: 0),
                                           child: label))
        }
        if !rows.isEmpty { children.append(panel) }
        if let footer = section.sectionFooter {
            children.append(try render(footer, at: path.appending(.child(2)), enabled: enabled,
                                       typography: FontContext(font: .caption, weight: typography.weight)))
        }
        return .stack(axis: "vertical", alignment: "start", spacing: 8, children: children)
    }

    private mutating func renderSlider(
        _ slider: any PreviewSlider, identity: ViewIdentity, enabled: Bool, typography: FontContext
    ) throws -> Element {
        let path = identity.path
        let label = try render(slider.sliderLabel, at: path.appending(.child(0)), enabled: enabled, typography: typography)
        let id = id(for: identity)
        let name = label.formControlName
        let range = nativeSlider(id: id, range: slider.range, name: name, enabled: enabled, action: slider.handle)
        var controls: [Element] = []
        if !(slider.minimumLabel is EmptyView) {
            controls.append(try render(slider.minimumLabel, at: path.appending(.child(1)), enabled: enabled, typography: typography))
        }
        controls.append(range)
        if !(slider.maximumLabel is EmptyView) {
            controls.append(try render(slider.maximumLabel, at: path.appending(.child(2)), enabled: enabled, typography: typography))
        }
        let track = Element.stack(axis: "horizontal", alignment: "center", spacing: 8, children: controls)
        guard !(slider.sliderLabel is EmptyView) else { return track }
        return .stack(axis: "vertical", alignment: "start", spacing: 0,
                      children: [name == nil ? label : .accessibilityHidden(child: label), track])
    }

    private mutating func nativeSlider(
        id: UInt32, range: SliderRange, name: String?, enabled: Bool, action: @escaping @MainActor (SliderEvent) -> Void
    ) -> Element {
        let environment = getCurrentEnvironment()
        if enabled {
            controls[id] = .slider { event in withPreviewEnvironment(environment) { action(event) } }
        }
        return .slider(id: id, range: range, enabled: enabled, accessibilityLabel: name, native: true,
                       tint: environment.previewTint?.previewRGBA)
    }

    private mutating func renderStepper(
        _ stepper: any PreviewStepper, at path: ViewPath, enabled: Bool, typography: FontContext
    ) throws -> Element {
        let label = try render(stepper.stepperLabel, at: path.appending(.child(0)), enabled: enabled, typography: typography)
        let name = label.formControlName
        var buttons: [Element] = []
        for (index, increment) in [false, true].enumerated() {
            let buttonPath = path.appending(.child(index + 1))
            let id = id(for: ViewIdentity(path: buttonPath, type: PreviewStepper.self))
            let symbolID = self.id(for: ViewIdentity(path: buttonPath, type: Text.self))
            let action = enabled ? stepper.stepAction(increment: increment) : nil
            if let action { registerTap(id, action: action) }
            let symbol = Element.text(id: symbolID, label: increment ? "+" : "−",
                                      ink: action == nil ? [151, 161, 179] : nil)
            let frame = FrameSpec(horizontal: FrameDimension(fixed: 44), vertical: FrameDimension(fixed: 44),
                                  horizontalAlignment: "center", verticalAlignment: "center")
            let verb = increment ? "Increase" : "Decrease"
            buttons.append(.buttonContent(id: id, enabled: action != nil, plain: true,
                                          accessibilityLabel: name.map { "\(verb) \($0)" } ?? verb,
                                          child: .frame(spec: frame, child: symbol)))
        }
        let fill = id(for: ViewIdentity(path: path.appending(.child(3)), type: Color.self))
        let separator = id(for: ViewIdentity(path: path.appending(.child(4)), type: SwiftOpenUI.Divider.self))
        buttons.insert(.divider(id: separator, thickness: 1, rgba: [108, 119, 138, 255]), at: 1)
        let pair = Element.stack(axis: "horizontal", alignment: "center", spacing: 0, children: buttons)
        let control = Element.clip(spec: ShapeSpec(radius: 8),
                                   child: .background(id: fill, rgba: [67, 78, 98, 255], child: pair))
        return .stack(axis: "horizontal", alignment: "center", spacing: 8,
                      children: [label, .spacer(minLength: 0), control])
    }

    private mutating func renderPicker(
        _ picker: any PreviewPickerInput, identity: ViewIdentity, enabled: Bool, typography: FontContext
    ) throws -> Element {
        let path = identity.path
        let label = try render(picker.pickerLabel, at: path.appending(.child(0)), enabled: enabled, typography: typography)
        let name = label.formControlName ?? picker.fallbackLabel
        let id = id(for: identity)
        if enabled {
            let environment = getCurrentEnvironment()
            controls[id] = .edit { value in withPreviewEnvironment(environment) { picker.edit(value) } }
        }
        let input = Element.pickerInput(id: id, label: name, picker: picker.pickerInput, enabled: enabled)
        let row = Element.stack(axis: "horizontal", alignment: "center", spacing: 8,
                                children: [label.formControlName == nil ? label : .accessibilityHidden(child: label),
                                           .spacer(minLength: 0), input])
        guard let color = picker as? any PreviewColorPicker, let binding = color.opacityBinding else { return row }
        let opacityID = self.id(for: ViewIdentity(path: path.appending(.child(1)), type: PreviewColorPicker.self))
        let opacity = nativeSlider(id: opacityID, range: SliderRange(minimum: 0, maximum: 1,
                                                                    value: binding.wrappedValue, step: 0.01),
                                   name: "\(name) opacity", enabled: enabled) { event in
            if event.kind == .set, let value = event.position, value.isFinite {
                binding.wrappedValue = min(max(value, 0), 1)
            }
        }
        return .stack(axis: "vertical", alignment: "start", spacing: 0, children: [row, opacity])
    }

    private mutating func renderList(
        _ list: any PreviewList, identity: ViewIdentity, enabled: Bool, typography: FontContext
    ) throws -> Element {
        let environment = getCurrentEnvironment()
        let refresh = enabled && environment.isScrollEnabled && !measuring ? environment.refresh : nil
        let state = measuring ? PreviewListState() : previousLists[identity] ?? PreviewListState()
        let listID = id(for: identity)
        lists[identity] = state
        let rows = ListRows(id: listID, state: state)
        let path = identity.path.appending(.child(0))
        let children = try renderStackChildren(list.listContent, at: path, enabled: enabled,
                                               typography: typography, list: rows)
        if !rows.openRowRendered { state.openRow = nil }

        let stack = Element.stack(axis: "vertical", alignment: "start", spacing: nil, children: children)
        let frame = FrameSpec(horizontal: .init(fixed: nil, minimum: 0, ideal: nil, maximum: .infinity),
                              vertical: .init(fixed: nil, minimum: nil, ideal: nil, maximum: nil),
                              horizontalAlignment: "start", verticalAlignment: "center")
        let content = Element.padding(top: 16, bottom: 16, leading: 16, trailing: 16,
                                      child: .frame(spec: frame, child: stack))
        let gestures = rows.hasActions || refresh != nil ? ListGestures(swipe: rows.hasActions, refresh: refresh != nil) : nil
        let scroll = Element.scroll(id: listID, axis: "vertical", listGestures: gestures,
                                    scrollEnabled: environment.isScrollEnabled, child: content)
        guard let refresh else {
            state.refreshPull.reset()
            return scroll
        }

        let pullID = id(for: ViewIdentity(path: path, type: PreviewListState.self))
        controls[pullID] = .gesture { event in
            if state.refreshPull.handle(event, refreshing: state.refreshing) { state.refresh(refresh, in: environment) }
        }
        let surface = state.refreshPull.surface(above: scroll, refreshing: state.refreshing)
        return .gesture(id: pullID, spec: .pullToRefresh(scrollID: listID), priority: .normal, child: surface)
    }

    private mutating func renderListRow(
        _ row: any View, at path: ViewPath, list: ListRows, enabled: Bool, typography: FontContext
    ) throws -> Element {
        let collector = RowActions()
        let previous = rowActions
        rowActions = collector
        let content: Element
        do {
            defer { rowActions = previous }
            content = try render(row, at: path, enabled: enabled, typography: typography)
        }
        let groups = collector.groups
        guard !groups.isEmpty else { return content }

        list.hasActions = true
        let state = list.state
        let rowID = id(for: ViewIdentity(path: path, type: RowActions.self))
        let reveal = state.openRow.flatMap { $0.id == rowID ? $0.reveal : nil }
        if reveal != nil { list.openRowRendered = true }
        let rtl = getCurrentEnvironment().layoutDirection == .rightToLeft
        let leftEdge: HorizontalEdge = rtl ? .leading : .trailing
        let rightEdge: HorizontalEdge = rtl ? .trailing : .leading
        let left = groups.first { $0.edge == leftEdge }
        let right = groups.first { $0.edge == rightEdge }
        controls[rowID] = .gesture { event in
            guard event.phase == .ended else { return }
            let distance = event.x - event.startX
            guard abs(distance) >= 36 else { return }
            guard let group = distance < 0 ? left : right else {
                if state.openRow?.id == rowID { state.openRow = nil }
                return
            }
            if group.allowsFullSwipe, abs(distance) >= max(96, event.width * 0.55),
               let first = group.actions.first, first.enabled {
                state.openRow = nil
                first.perform()
            } else {
                state.openRow = (rowID, .edge(group.edge))
            }
        }

        let disclosureID = id(for: ViewIdentity(path: path, type: ListRows.self))
        registerTap(disclosureID) {
            if state.openRow?.id == rowID {
                state.openRow = nil
            } else {
                state.openRow = (rowID, .all)
            }
        }
        let disclosure = Element.button(id: disclosureID, label: "…", enabled: true,
                                        accessibilityLabel: reveal == nil ? "Show row actions" : "Hide row actions",
                                        font: typography.spec)
        let row = Element.stack(axis: "horizontal", alignment: "center", spacing: 4, children: [
            .frame(spec: FrameSpec(horizontal: FrameDimension(fixed: nil, minimum: 0, ideal: nil, maximum: .infinity),
                                   vertical: FrameDimension(fixed: nil, minimum: 36, ideal: nil, maximum: nil),
                                   horizontalAlignment: "start", verticalAlignment: "center"), child: content),
            disclosure,
        ])
        var surface = row
        if let reveal {
            let shown = groups.filter { reveal == .all || reveal == .edge($0.edge) }
            let alignLeft = shown.count == 1 && shown.first?.edge == rightEdge
            var buttons: [Element] = []
            for group in shown {
                let indexed = Array(group.actions.enumerated())
                for (index, action) in group.edge == rightEdge ? indexed : Array(indexed.reversed()) {
                    let actionPath = path.appending(.child(group.edge == .leading ? 1 : 2)).appending(.child(index))
                    let buttonID = id(for: ViewIdentity(path: actionPath, type: RowAction.self))
                    if action.enabled {
                        registerTap(buttonID) {
                            state.openRow = nil
                            action.perform()
                        }
                    }
                    let label = try withPreviewEnvironment(action.environment) {
                        try render(action.button.previewLabel, at: actionPath, enabled: action.enabled, typography: typography)
                    }
                    let padded = Element.padding(top: 8, bottom: 8, leading: 10, trailing: 10, child: label)
                    let ink = Element.foreground(rgba: action.enabled ? [255, 255, 255, 255] : [228, 228, 230, 255], child: padded)
                    let button = Element.buttonContent(id: buttonID, enabled: action.enabled, plain: true, child: ink)
                    let fill = action.environment.previewTint?.previewRGBA
                        ?? (action.button.previewRole == .destructive ? [198, 40, 40, 255] : [60, 78, 110, 255])
                    let background = id(for: ViewIdentity(path: actionPath, type: RowActionGroup.self))
                    buttons.append(.background(id: background, rgba: action.enabled ? fill : [91, 91, 97, 255], child: button))
                }
            }
            let strip = Element.stack(axis: "horizontal", alignment: "center", spacing: 2, children: buttons)
            let decoration = Element.padding(top: 0, bottom: 0, leading: 0, trailing: 48, child: strip)
            surface = .layer(front: true, horizontal: alignLeft ? "start" : "end", vertical: "center",
                             child: row, decoration: decoration)
        }
        return .gesture(id: rowID, spec: .rowSwipe(scrollID: list.id, left: left != nil || reveal != nil,
                                                   right: right != nil || reveal != nil),
                        priority: .normal, child: surface)
    }

    private func collectRowActions(_ view: any View, enabled: Bool, environment: EnvironmentValues,
                                   depth: Int = 0) -> [RowAction] {
        guard depth < 64 else { return [] }
        if let button = view as? any PreviewButton {
            return [RowAction(button: button, enabled: enabled, environment: environment)]
        }
        if let wrapper = view as? any PreviewDisabled {
            return collectRowActions(wrapper.disabledContent, enabled: enabled && !wrapper.isDisabled,
                                     environment: environment, depth: depth + 1)
        }
        if let modifier = view as? any PreviewEnvironmentModifier {
            return collectRowActions(modifier.environmentContent, enabled: enabled, environment: modifier.applying(to: environment),
                                     depth: depth + 1)
        }
        if let erased = view as? AnyView {
            return collectRowActions(erased.wrapped, enabled: enabled, environment: environment, depth: depth + 1)
        }
        return (stackElements(of: view) ?? []).flatMap {
            collectRowActions($0.view, enabled: enabled, environment: environment, depth: depth + 1)
        }
    }

    private mutating func renderProgress(
        _ progress: PreviewProgress, identity: ViewIdentity, path: ViewPath, enabled: Bool, typography: FontContext
    ) throws -> Element {
        let environment = getCurrentEnvironment()
        let fraction = progress.configuration.fractionCompleted
        let diameter = progress.diameter(in: environment)
        let dark = environment.colorScheme == .dark
        let tint = (environment.previewTint ?? progress.tint)?.previewRGBA
            ?? (progress.circular ? (dark ? [174, 174, 178, 255] : [142, 142, 147, 255])
                                    : (dark ? [10, 132, 255, 255] : [0, 122, 255, 255]))
        let indicator = Element.progressIndicator(
            id: id(for: ViewIdentity(path: path.appending(.child(0)), type: PreviewProgress.self)),
            diameter: diameter, fraction: fraction, rgba: tint
        )
        let labelInk: [UInt8] = dark ? [174, 174, 178, 255] : [142, 142, 147, 255]
        var children = progress.circular ? [indicator] : []
        if let label = progress.configuration.label, !(label.wrapped is EmptyView) {
            let content = try render(label, at: path.appending(.child(1)), enabled: enabled, typography: typography)
            children.append(progress.circular ? .foreground(rgba: labelInk, child: content) : content)
        }
        if !progress.circular { children.append(indicator) }
        let alignment = progress.circular ? "center" : "start"
        var content = Element.stack(axis: "vertical", alignment: alignment,
                                    spacing: progress.circular ? 6.4 : 4, children: children)
        if let current = progress.configuration.currentValueLabel, !(current.wrapped is EmptyView) {
            let valueLabel = try render(current, at: path.appending(.child(2)), enabled: enabled,
                                        typography: FontContext(font: .caption, weight: typography.weight))
            content = .stack(axis: "vertical", alignment: alignment, spacing: progress.circular ? 2 : 4,
                             children: [content, .accessibilityHidden(child: .foreground(rgba: labelInk, child: valueLabel))])
        }
        return .progress(id: id(for: identity), fraction: fraction, child: content)
    }

    private mutating func enqueueModal(
        _ presentation: ModalPresentation, kind: ModalKind, at path: ViewPath, presenter: Any.Type, typography: FontContext,
        onDismiss: (() -> Void)? = nil, overlay: PreviewOverlayStyle?, anchor: UInt32?
    ) {
        let identity = ViewIdentity(path: path.appending(.child(1)).appending(.element(presentation.key)), type: presenter)
        let environment = getCurrentEnvironment()
        let callback = onDismiss.map { dismiss in
            { @MainActor in withPreviewEnvironment(environment, dismiss) }
        }
        let modal = ActiveModal(identity: identity, lifetime: previousModals[identity] ?? ModalLifetime(),
                                onDismiss: callback)
        pendingModal = PendingModal(modal: modal, kind: kind, presentation: presentation,
                                    environment: environment, typography: typography, overlay: overlay, anchor: anchor)
    }

    private mutating func renderMenuTrigger(
        _ trigger: PreviewMenuTrigger, at identity: ViewIdentity, enabled: Bool, typography: FontContext
    ) throws -> Element {
        hasModalModifier = true
        let control = id(for: identity)
        let binding = trigger.presented
        let presentation = enabled && pendingModal == nil ? ModalPresentation(isPresented: binding, content: trigger.actions) : nil
        if let presentation {
            enqueueModal(presentation, kind: .menu, at: identity.path, presenter: PreviewMenuTrigger.self, typography: typography,
                         overlay: PreviewOverlayStyle(title: trigger.title, attachment: .rect(.bounds)), anchor: control)
        }
        let path = identity.path.appending(.child(0))
        let child: Element
        if trigger.isContextMenu {
            let label = try render(trigger.label, at: path, enabled: enabled, typography: typography)
            if enabled, gesturesEnabled {
                controls[control] = .gesture { event in
                    if event.phase == .recognized { binding.wrappedValue = true }
                }
                child = .gesture(id: control, spec: .longPress(minimumDuration: 0.5, maximumDistance: 10, reportsPressing: false),
                                 priority: .high, contextMenu: true, child: label)
            } else {
                child = label
            }
        } else {
            if enabled { registerTap(control) { binding.wrappedValue = true } }
            var label = try render(trigger.label, at: path, enabled: enabled, typography: typography)
            let inMenu = presentationActions != nil
            if inMenu { label = navigationFrame(height: 44, child: label) }
            let style = getCurrentEnvironment().buttonStyle
            let chrome: ButtonChrome? = switch style {
            case .automatic, .plain: nil
            case .bordered: inMenu ? nil : .bordered
            case .borderedProminent: inMenu ? nil : .borderedProminent
            }
            child = .buttonContent(id: control, enabled: enabled, plain: style == .plain || inMenu,
                                   chrome: chrome, menuTrigger: true, child: label)
        }
        return presentation == nil ? child : .presentationAnchor(id: control, child: child)
    }

    private mutating func renderDialog(
        _ dialog: PreviewDialogContent, at path: ViewPath, enabled: Bool, typography: FontContext
    ) throws -> Element {
        let actions = presentationActions
        presentationActions = nil
        var children: [Element] = []
        if let title = dialog.title {
            children.append(try render(title.font(.headline), at: path.appending(.child(0)),
                                       enabled: enabled, typography: typography))
        }
        children.append(try render(dialog.message, at: path.appending(.child(1)), enabled: enabled, typography: typography))
        presentationActions = actions
        children.append(try render(dialog.actions, at: path.appending(.child(2)), enabled: enabled, typography: typography))
        return .stack(axis: "vertical", alignment: "center", spacing: 8, children: children)
    }

    private mutating func renderPresentationButton(
        _ button: any PreviewButton, id: UInt32, at path: ViewPath, enabled: Bool, typography: FontContext
    ) throws -> Element {
        var font = typography
        if button.previewRole == .cancel { font.weight = .semibold }
        var label = try render(button.previewLabel, at: path, enabled: enabled, typography: font)
        if button.previewRole == .destructive {
            label = .foreground(rgba: Color(uiColor: .systemRed).previewRGBA, child: label)
        }
        let row = navigationFrame(height: 44, child: label)
        return .buttonContent(id: id, enabled: enabled, plain: true, child: row)
    }

    mutating func presentModals(over root: Element, enabled: Bool = true) throws -> Element {
        guard hasModalModifier else { return root }
        var displayed = root
        var pages = navigationPages ?? [id(for: ViewIdentity(path: .root, type: ActiveModal.self))]
        var dismissMenuChain: (() -> Void)?
        while let request = pendingModal {
            pendingModal = nil
            navigation = nil
            navigationPages = nil
            controls.removeAll()
            // A sheet leaves its presenter visible. Full-screen covers retain the existing
            // visibility lifecycle, while publishers and change observers stay mounted.
            if request.kind == .fullScreenCover {
                lifecycleEffects.removeAll { _, _, effect in
                    switch effect {
                    case .receive, .change: return false
                    default: return true
                    }
                }
            }
            let modal = request.modal
            let page = id(for: modal.identity)
            activeModals.append(modal)
            let dismiss: () -> Void = {
                guard modal.lifetime.isActive else { return }
                request.presentation.dismiss()
            }
            var environment = request.environment.setting(\.dismiss, to: DismissAction(handler: dismiss))
            environment.isPresented = true
            let path = modal.identity.path
            sheetOptions = request.kind == .sheet ? SheetOptions() : nil
            if request.kind == .menu {
                let parentDismiss = dismissMenuChain
                dismissMenuChain = {
                    dismiss()
                    parentDismiss?()
                }
            } else {
                dismissMenuChain = nil
            }
            let actions = request.kind != .popover && request.overlay != nil
                ? PresentationActions(dismiss: dismissMenuChain ?? dismiss) : nil
            presentationActions = actions
            let child = try withPreviewEnvironment(environment) {
                try render(request.presentation.content(), at: path.appending(.child(0)),
                           enabled: enabled, typography: request.typography)
            }
            presentationActions = nil
            presentationOverlay = nil
            if let style = request.overlay {
                displayed = try withPreviewEnvironment(environment) {
                    try renderOverlay(child, over: displayed, request: request, page: page, style: style, enabled: enabled,
                                      actions: actions, dismiss: dismiss)
                }
            } else if let options = sheetOptions {
                displayed = withPreviewEnvironment(environment) {
                    renderSheet(child, over: displayed, modal: modal, options: options, dismiss: dismiss)
                }
            } else {
                let background = id(for: ViewIdentity(path: path.appending(.child(1)), type: Color.self))
                displayed = .background(id: background, rgba: Color(uiColor: .systemBackground).previewRGBA,
                                        child: navigationFrame(child: child))
            }
            pages.append(page)
            pages.append(contentsOf: navigationPages ?? [])
        }
        navigationPages = pages
        return displayed
    }

    private mutating func renderOverlay(
        _ child: Element, over presenter: Element, request: PendingModal, page: UInt32, style: PreviewOverlayStyle,
        enabled: Bool, actions: PresentationActions?, dismiss: @escaping () -> Void
    ) throws -> Element {
        let path = request.modal.identity.path
        let panelID = id(for: ViewIdentity(path: path.appending(.child(1)), type: Color.self))
        let hostID = id(for: ViewIdentity(path: path.appending(.child(2)), type: Element.self))
        let cancelID = id(for: ViewIdentity(path: path.appending(.child(3)), type: DismissAction.self))
        let kind = request.kind
        var content = child
        if let actions, (kind == .alert && actions.count == 0) || (kind == .confirmationDialog && !actions.hasCancel) {
            let title = kind == .alert ? "OK" : "Cancel"
            let button = Button(title, role: .cancel, action: {})
            presentationActions = actions
            let fallback = try render(button, at: path.appending(.child(4)), enabled: enabled, typography: request.typography)
            presentationActions = nil
            content = .stack(axis: "vertical", alignment: "center", spacing: 8, children: [child, fallback])
        }
        if enabled {
            registerTap(cancelID) {
                guard request.modal.lifetime.isActive else { return }
                if kind != .menu, let cancel = actions?.cancel { cancel() } else { dismiss() }
            }
        }

        let host = Preview.geometry(hostID)?.rect
        let bounds = Preview.geometry(panelID)?.rect
        presentationOverlay = PresentationOverlay(
            id: page, role: kind == .menu ? .menu : kind == .alert ? .alertdialog : .dialog,
            label: style.title, cancel: cancelID,
            preferredFocus: kind == .alert ? actions?.cancelID : nil, outside: kind == .alert ? nil : bounds
        )
        hasGeometryReaders = true
        let width = max(0, min(kind == .menu ? 224 : 336, Double(host?.width ?? viewport.width) - 24))
        let padded = Element.padding(top: 12, bottom: 12, leading: 12, trailing: 12, child: content)
        let panel = Element.presentationAnchor(id: panelID, child: .clip(
            id: panelID, spec: ShapeSpec(radius: 16, continuous: true),
            child: .background(id: panelID, rgba: Color(uiColor: .systemBackground).previewRGBA,
                               child: navigationFrame(width: width, child: padded))
        ))
        let blocked = Element.presentationAnchor(id: hostID, child: inertPresenter(presenter))
        let backdrop = Element.layer(front: true, horizontal: "center", vertical: "center", child: blocked,
                                     decoration: .color(id: hostID, rgba: [0, 0, 0, kind == .menu ? 24 : 51]))
        if let host, let bounds, let anchor = request.anchor.flatMap(Preview.geometry)?.rect {
            let origin = style.position(panel: bounds, in: host, attachedTo: anchor,
                                        direction: request.environment.layoutDirection)
            return .layer(front: true, horizontal: "start", vertical: "start", child: backdrop,
                          decoration: .offset(x: origin.x, y: origin.y, child: panel))
        }
        if kind == .confirmationDialog {
            return .layer(front: true, horizontal: "center", vertical: "end", child: backdrop,
                          decoration: .padding(top: 0, bottom: 8, leading: 0, trailing: 0, child: panel))
        }
        return .layer(front: true, horizontal: "center", vertical: "center", child: backdrop, decoration: panel)
    }

    private func inertPresenter(_ presenter: Element) -> Element {
        navigationFrame(child: .accessibilityHidden(child: .hitTestingDisabled(child: presenter)))
    }

    private mutating func renderSheet(
        _ child: Element, over presenter: Element, modal: ActiveModal, options: SheetOptions, dismiss: @escaping () -> Void
    ) -> Element {
        let path = modal.identity.path
        let viewportHeight = Double(viewport.height)
        let (configured, selection) = options.detents ?? ([.large], nil)
        let detents = (configured.isEmpty ? [.large] : configured).sorted {
            $0.precedes($1, in: viewportHeight)
        }
        let requested = selection?.wrappedValue ?? modal.lifetime.detent
        let current = requested.flatMap { detents.contains($0) ? $0 : nil } ?? detents[0]
        let height = current.height(in: viewportHeight)
        let expanded = detents.first { $0.height(in: viewportHeight) > height }
        let collapsed = detents.last { $0.height(in: viewportHeight) < height }
        let canDismiss = options.interactiveDismissDisabled != true
        let visibility = options.dragIndicator ?? .automatic
        let showsIndicator = visibility == .visible || (visibility == .automatic && detents.count > 1)
        let headerHeight = min(24, height / 2)

        let empty = Element.stack(axis: "vertical", alignment: "center", spacing: 0, children: [])
        var header = empty
        if showsIndicator {
            let indicator = id(for: ViewIdentity(path: path.appending(.child(3)), type: Color.self))
            header = navigationFrame(width: 36, height: 5, child: .shape(
                id: indicator, spec: ShapeSpec(radius: 2.5), rgba: [128, 128, 128, 148], stroke: nil
            ))
        }
        header = navigationFrame(width: min(96, Double(viewport.width)), height: headerHeight, child: header)
        if expanded != nil || collapsed != nil || canDismiss {
            let handle = id(for: ViewIdentity(path: path.appending(.child(4)), type: SheetOptions.self))
            let environment = getCurrentEnvironment()
            controls[handle] = .gesture { event in
                let distance = event.y - event.startY
                guard event.phase == .ended, modal.lifetime.isActive,
                      abs(distance) >= 44, abs(distance) > abs(event.x - event.startX) else { return }
                withPreviewEnvironment(environment) {
                    if let next = distance < 0 ? expanded : collapsed {
                        if let selection { selection.wrappedValue = next }
                        else { modal.lifetime.detent = next }
                    } else if distance > 0, canDismiss {
                        dismiss()
                    }
                }
            }
            header = .gesture(id: handle, spec: .drag(minimumDistance: 10), priority: .normal,
                              blocksTouchScroll: true, child: header)
        }
        let body = Element.clip(spec: ShapeSpec(), child: navigationFrame(height: height - headerHeight, child: child))
        let background = id(for: ViewIdentity(path: path.appending(.child(1)), type: Color.self))
        let panel = Element.clip(id: background, spec: ShapeSpec(
            radius: options.cornerRadius ?? SheetOptions.defaultCornerRadius, continuous: true, topCornersOnly: true
        ), child: .background(
            id: background, rgba: (options.background ?? Color(uiColor: .systemBackground)).previewRGBA,
            child: .stack(axis: "vertical", alignment: "center", spacing: 0, children: [header, body])
        ))
        let scrim = id(for: ViewIdentity(path: path.appending(.child(2)), type: Color.self))
        let blocked = inertPresenter(presenter)
        let dimmed = Element.layer(front: true, horizontal: "center", vertical: "center", child: blocked,
                                   decoration: .color(id: scrim, rgba: [0, 0, 0, 51]))
        return .layer(front: true, horizontal: "center", vertical: "end", child: dimmed, decoration: panel)
    }

    private mutating func renderUIView<R: UIViewRepresentable>(
        _ representable: R, identity: ViewIdentity, enabled: Bool
    ) throws -> Element {
        let host = previousUIViews[identity] as? PreviewUIView<R.UIViewType, R.Coordinator>
            ?? PreviewUIView(representable, window: uiWindow)
        uiViews[identity] = host
        let snapshot = try host.render(representable, id: id(for: identity), enabled: enabled, measuring: measuring)
        return collectUIKitControls(snapshot)
    }

    private mutating func renderUIViewController<R: UIViewControllerRepresentable>(
        _ representable: R, identity: ViewIdentity, enabled: Bool
    ) throws -> Element {
        let host = previousUIViews[identity] as? PreviewUIView<R.UIViewControllerType, R.Coordinator>
            ?? PreviewUIView(representable, window: uiWindow)
        uiViews[identity] = host
        let snapshot = try host.render(representable, id: id(for: identity), enabled: enabled, measuring: measuring)
        return collectUIKitControls(snapshot)
    }

    private mutating func collectUIKitControls(_ snapshot: (Element, [UInt32: Control])) -> Element {
        let (tree, actions) = snapshot
        let environment = getCurrentEnvironment()
        for (id, action) in actions {
            switch action {
            case .tap(let tap): controls[id] = .tap { withPreviewEnvironment(environment, tap) }
            case .edit(let edit): controls[id] = .edit { value in
                withPreviewEnvironment(environment) { edit(value) }
            }
            case .focus(let update): controls[id] = .focus { focused in
                withPreviewEnvironment(environment) { update(focused) }
            }
            case .slider(let action): controls[id] = .slider { event in
                withPreviewEnvironment(environment) { action(event) }
            }
            case .web(let event): controls[id] = .web { message in
                withPreviewEnvironment(environment) { event(message) }
            }
            case .scroll(let action): controls[id] = .scroll { revision, offset, finished in
                withPreviewEnvironment(environment) { action(revision, offset, finished) }
            }
            case .gesture(let action): controls[id] = .gesture { event in
                withPreviewEnvironment(environment) { action(event) }
            }
            case .drop:
                controls[id] = action
            }
        }
        return tree
    }

    private mutating func renderGesture(_ modifier: any PreviewGestureModifier, identity: ViewIdentity,
                                        childPath: ViewPath, enabled: Bool, typography: FontContext) throws -> Element {
        let inherited = gesturesEnabled
        gesturesEnabled = inherited && modifier.mask.contains(.subviews)
        defer { gesturesEnabled = inherited }
        let child = try render(modifier.gestureContent, at: childPath, enabled: enabled, typography: typography)
        guard inherited, enabled, modifier.mask.contains(.gesture) else { return child }
        let (spec, action) = try modifier.previewRegistration()
        try validatePreviewGesture(spec)
        let id = id(for: identity)
        let environment = getCurrentEnvironment()
        controls[id] = .gesture { event in
            withPreviewEnvironment(environment) { action(event) }
        }
        return .gesture(id: id, spec: spec, priority: modifier.priority, child: child)
    }

    private mutating func registerTap(_ id: UInt32, action: @escaping @MainActor () -> Void) {
        let environment = getCurrentEnvironment()
        controls[id] = .tap { withPreviewEnvironment(environment, action) }
    }

    private mutating func registerEdit(_ id: UInt32, action: @escaping @MainActor (String) -> Void) {
        let environment = getCurrentEnvironment()
        controls[id] = .edit { value in withPreviewEnvironment(environment) { action(value) } }
    }

    private mutating func renderSelectionRow(
        _ label: any View, value: AnyHashable, selection: SplitSelection, id: UInt32, at path: ViewPath,
        enabled: Bool, typography: FontContext
    ) throws -> Element {
        let select: @MainActor () -> Void = { selection.select(value) }
        if enabled { registerTap(id, action: navigation?.selectionAction(select) ?? select) }
        let content = try render(label, at: path, enabled: enabled, typography: typography)
        let touchTarget = FrameSpec(
            horizontal: .init(fixed: nil, minimum: 0, ideal: nil, maximum: .infinity),
            vertical: .init(fixed: nil, minimum: 44, ideal: nil, maximum: nil),
            horizontalAlignment: "start", verticalAlignment: "center"
        )
        let inset = Element.padding(top: 0, bottom: 0, leading: 12, trailing: 12, child: content)
        let row = Element.buttonContent(id: id, enabled: enabled, plain: true, child: .frame(spec: touchTarget, child: inset))
        guard selection.isSelected(value) else { return row }
        let decoration = self.id(for: ViewIdentity(path: path, type: SplitSelection.self))
        let background = Element.background(id: decoration, rgba: [70, 133, 220, 80], child: row)
        return .accessibility(id: id, modifier: .traits(adding: AccessibilityTraits.isSelected.rawValue, removing: 0),
                              child: background)
    }

    private mutating func inputFocus(at path: ViewPath, enabled: Bool) -> InputFocus? {
        guard enabled, let focusBinding else { return nil }
        let control = id(for: ViewIdentity(path: path, type: PreviewFocusBinding.self))
        controls[control] = .focus(focusBinding.update)
        return InputFocus(id: control, focused: focusBinding.focused)
    }

    private mutating func renderPicker(
        _ picker: Picker, identity: ViewIdentity, enabled: Bool, typography: FontContext
    ) -> Element {
        let enabled = enabled && !picker.options.isEmpty && picker.onChanged != nil
        if picker.style == .automatic {
            let control = id(for: identity)
            if enabled {
                registerEdit(control) { value in
                    guard let index = Int(value), picker.options.indices.contains(index) else { return }
                    picker.onChanged?(index)
                }
            }
            return .picker(id: control, label: picker.label, options: picker.options,
                           selected: picker.selected, enabled: enabled)
        }

        let segments = picker.options.enumerated().map { index, title in
            let path = identity.path.appending(.child(index))
            return selectionButton(title, at: path, selected: picker.selected == index,
                                   enabled: enabled, typography: typography) { picker.onChanged?(index) }
        }
        let control = id(for: identity)
        let row = Element.stack(axis: "horizontal", alignment: "center", spacing: 2, children: segments)
        return .accessibility(id: control, modifier: .label(value: picker.label),
                              child: .accessibility(id: control, modifier: .children(behavior: .contain), child: row))
    }

    private mutating func renderTabs(
        _ tabs: any PreviewTabs, at path: ViewPath, enabled: Bool, typography: FontContext
    ) throws -> Element {
        let pages = tabs.tabPages
        guard Set(pages.map(\.key)).count == pages.count else {
            throw PreviewFailure("TabView requires distinct selection values.")
        }
        guard let selected = pages.first(where: { tabs.isSelected($0) }) ?? pages.first else {
            return .stack(axis: "vertical", alignment: "center", spacing: 0, children: [])
        }
        let selectedPath = path.appending(.element(selected.key))
        let paths = pages.map { path.appending(.element($0.key)) }
        let inactivePages = retainNavigation(under: Set(paths.filter { $0 != selectedPath }), depth: selectedPath.components.count)
        let outerPages = navigationPages ?? []
        navigationPages = nil
        let content = try render(selected.content, at: selectedPath.appending(.child(0)),
                                 enabled: enabled, typography: typography)
        let selectedPage = id(for: ViewIdentity(path: selectedPath, type: PreviewTabPage.self))
        navigationPages = outerPages + inactivePages + [selectedPage] + (navigationPages ?? [])
        let buttons = zip(pages, paths).map { page, tabPath in
            selectionButton(page.title, at: tabPath.appending(.child(1)), selected: page.key == selected.key,
                            enabled: enabled, typography: typography) { tabs.select(page) }
        }
        let bar = Element.stack(axis: "horizontal", alignment: "center", spacing: 2, children: buttons)
        return .stack(axis: "vertical", alignment: "center", spacing: 2,
                      children: [navigationFrame(child: content), bar])
    }

    private mutating func retainNavigation(under inactive: Set<ViewPath>, depth: Int) -> [UInt32] {
        guard !inactive.isEmpty else { return [] }
        func isInactive(_ identity: ViewIdentity) -> Bool {
            inactive.contains(ViewPath(Array(identity.path.components.prefix(depth))))
        }

        // Hidden tabs and columns keep their state without exposing controls or running their bodies.
        for (identity, value) in previousStorage where isInactive(identity) { storage[identity] = value }
        for (identity, value) in previousIDs where isInactive(identity) { ids[identity] = value }
        for (identity, stack) in previousNavigationStacks where isInactive(identity) {
            navigationStacks[identity] = stack
            if !measuring { stack.activePage = nil }
        }
        return previousIDs.compactMap { identity, value in
            let isPage = identity.type == ObjectIdentifier(PreviewTabPage.self)
                || identity.type == ObjectIdentifier(NavigationContext.self)
            return isPage && isInactive(identity) ? value : nil
        }

    }

    private mutating func takeNavigationChrome() -> [NavigationChrome] {
        let chrome = pendingChrome.reversed().filter { !$0.consumed }
        for modifier in chrome { modifier.consumed = true }
        return chrome
    }

    private mutating func renderSplitNavigation(
        _ split: any PreviewNavigationSplit, at identity: ViewIdentity, enabled: Bool, typography: FontContext
    ) throws -> Element {
        let columns = split.columns
        let compact = getCurrentEnvironment().horizontalSizeClass == .compact
        let local = SplitNavigationState()
        restoreState(of: local, identity: identity)
        let preferredColumn = split.preferredCompactColumn ?? local.$column
        let visibility = split.columnVisibility ?? local.$visibility
        let selected = columns.firstIndex { $0.column == preferredColumn.wrappedValue } ?? 0
        let firstVisible: Int
        switch visibility.wrappedValue {
        case .automatic, .all: firstVisible = 0
        case .doubleColumn: firstVisible = max(0, columns.count - 2)
        case .detailOnly: firstVisible = columns.count - 1
        }
        let visible = compact ? selected...selected : firstVisible...(columns.count - 1)
        let paths = columns.map { identity.path.appending(.element($0.column)) }
        let inactive = Set(paths.indices.filter { !visible.contains($0) }.map { paths[$0] })
        navigationPages = (navigationPages ?? []) + retainNavigation(under: inactive, depth: identity.path.components.count + 1)
        let chrome = takeNavigationChrome()
        var panes: [Element] = []
        for index in visible {
            let (column, root) = columns[index]
            let leading: NavigationLeadingButton?
            if compact, index > 0 {
                let previous = columns[index - 1].column
                leading = .back { preferredColumn.wrappedValue = previous }
            } else if !compact, index == firstVisible {
                let sidebarVisible = firstVisible == 0
                leading = NavigationLeadingButton(label: sidebarVisible ? "Hide Sidebar" : "Show Sidebar", glyph: "▥") {
                    visibility.wrappedValue = sidebarVisible ? .detailOnly : .all
                }
            } else {
                leading = nil
            }
            let advance: (@MainActor () -> Void)?
            if index + 1 < columns.count {
                let next = columns[index + 1].column
                advance = { preferredColumn.wrappedValue = next }
            } else {
                advance = nil
            }
            let columnChrome = chrome.filter { modifier in
                if let search = modifier.search {
                    if case .sidebar = search.placement { return column == .sidebar }
                    return index == (columns.count == 3 ? 1 : 0)
                }
                return compact || column == .detail
            }
            let stack = root as? any PreviewNavigationStack
            let pane = try renderNavigation(
                stack?.navigationRoot ?? root, binding: stack?.navigationBinding,
                identity: ViewIdentity(path: paths[index], type: NavigationContext.self), enabled: enabled,
                typography: typography, chrome: columnChrome, leading: leading, advanceColumn: advance
            )
            if compact { return pane }
            if index > firstVisible {
                let divider = id(for: ViewIdentity(path: paths[index], type: SwiftOpenUI.Divider.self))
                panes.append(.divider(id: divider, thickness: 1 / Double(getCurrentEnvironment().displayScale),
                                      rgba: [127, 127, 127, 100]))
            }
            let idealWidth = column == .sidebar ? Double(max(0, split.sidebarWidth)) : 320
            let width = column == .detail ? nil : min(idealWidth, Double(viewport.width) * 0.30)
            panes.append(navigationFrame(width: width, child: pane))
        }
        // The regular layout keeps its focus scope when another column changes visibility or pushes a page.
        let widePage = id(for: ViewIdentity(path: identity.path, type: NavigationContext.self))
        navigationPages?.append(widePage)
        return .stack(axis: "horizontal", alignment: "center", spacing: 0, children: panes)
    }

    private mutating func selectionButton(
        _ title: String, at path: ViewPath, selected: Bool, enabled: Bool, typography: FontContext,
        action: @escaping @MainActor () -> Void
    ) -> Element {
        let control = id(for: ViewIdentity(path: path, type: Button<Text>.self))
        if enabled { registerTap(control, action: action) }
        let dark = getCurrentEnvironment().colorScheme == .dark
        let fill: [UInt8] = selected ? (dark ? [54, 90, 135, 255] : [194, 223, 255, 255])
            : (dark ? [38, 43, 51, 255] : [230, 235, 243, 255])
        let ink: [UInt8] = dark ? [245, 247, 251, 255] : [19, 34, 54, 255]
        let frame = FrameSpec(
            horizontal: .init(fixed: nil, minimum: 0, ideal: nil, maximum: .infinity),
            vertical: .init(fixed: 44, minimum: nil, ideal: nil, maximum: nil),
            horizontalAlignment: "center", verticalAlignment: "center"
        )
        let button = Element.button(id: control, label: title, enabled: enabled, labelFrame: frame,
                                    font: typography.spec, plain: true)
        let decoration = id(for: ViewIdentity(path: path, type: Color.self))
        let surface = Element.background(id: decoration, rgba: fill, child: .foreground(rgba: ink, child: button))
        return selected ? .accessibility(id: control, modifier: .traits(adding: AccessibilityTraits.isSelected.rawValue, removing: 0),
                                          child: surface) : surface
    }

    private mutating func renderTextField(
        _ label: String, text: Binding<String>, identity: ViewIdentity, enabled: Bool,
        typography: FontContext, secure: Bool? = nil
    ) -> Element {
        let field = id(for: identity)
        let environment = getCurrentEnvironment()
        var submitAction: UInt32?
        if enabled {
            registerEdit(field) { text.wrappedValue = $0 }
            if let submit = environment.submitAction {
                let control = id(for: ViewIdentity(path: identity.path, type: TextFieldSubmitAction.self))
                registerTap(control) { submit() }
                submitAction = control
            }
        }
        let mode = environment.previewInputMode
        let hint = environment.previewEnterKeyHint
        let input = mode != nil || hint != nil || submitAction != nil
            ? TextInputOptions(inputMode: mode, enterKeyHint: hint, submitAction: submitAction)
            : nil
        return .textField(id: field, label: label, value: text.wrappedValue, enabled: enabled,
                          font: typography.spec, secure: secure, input: input,
                          inputFocus: inputFocus(at: identity.path, enabled: enabled))
    }

    private mutating func renderButton(
        _ label: any View,
        id: UInt32,
        at path: ViewPath,
        enabled: Bool,
        typography: FontContext,
        style: ButtonStyleType
    ) throws -> Element {
        let plain = style == .plain
        let chrome: ButtonChrome? = switch style {
        case .automatic, .plain: nil
        case .bordered: .bordered
        case .borderedProminent: .borderedProminent
        }
        if !plain, getCurrentEnvironment().lineLimit == nil,
           let simple = renderButtonLabel(label, id: id, at: path, enabled: enabled,
                                          typography: typography, chrome: chrome) {
            return simple
        }
        let content = try render(label, at: path, enabled: enabled, typography: typography)
        return .buttonContent(id: id, enabled: enabled, plain: plain, chrome: chrome, child: content)
    }

    private mutating func renderNavigation(
        _ root: any View, binding: Binding<NavigationPath>?, identity: ViewIdentity,
        enabled: Bool, typography: FontContext, chrome: [NavigationChrome],
        leading: NavigationLeadingButton? = nil, advanceColumn: (@MainActor () -> Void)? = nil
    ) throws -> Element {
        let state = previousNavigationStacks[identity] ?? NavigationStackState()
        navigationStacks[identity] = state
        let context = NavigationContext(binding: binding, state: state, advanceColumn: advanceColumn)
        navigationUpdates.append(context)
        let outerNavigation = navigation
        navigation = context
        defer { navigation = outerNavigation }

        let surroundingControls = controls
        let surroundingEffectCount = lifecycleEffects.count
        let surroundingModal = pendingModal
        let surroundingSheetOptions = sheetOptions
        var values = context.values[...]
        let outerPages = navigationPages
        let inheritedEnvironment = getCurrentEnvironment()
        var pagePath = identity.path.appending(.child(0))
        var page = root
        var presentation: NavigationPresentation?
        var pop: (@MainActor () -> Void)?
        var pageIDs: [UInt32] = []
        var displayed: Element

        var coveredSubscriptions: [(ViewPath, Any.Type, PreviewLifecycleEffect)] = []
        // Covered pages stay mounted for publishers. Controls and visibility effects belong to the top page.
        while true {
            context.page = id(for: ViewIdentity(path: pagePath, type: NavigationContext.self))
            pop = pageIDs.isEmpty ? nil : context.popAction(presentation: presentation)
            pageIDs.append(context.page)
            let displayMode = context.bar.displayMode
            context.bar = NavigationBar(displayMode: displayMode, chrome: chrome)
            controls = surroundingControls
            lifecycleEffects.removeSubrange(surroundingEffectCount...)
            pendingModal = surroundingModal
            sheetOptions = surroundingSheetOptions
            navigationPages = nil
            var environment = presentation?.environment ?? inheritedEnvironment
            if let pop { environment = environment.setting(\.dismiss, to: DismissAction(handler: pop)) }
            displayed = try withPreviewEnvironment(environment) {
                try render(page, at: pagePath.appending(.child(0)), enabled: enabled, typography: typography)
            }

            if let route = values.popFirst() {
                guard let next = context.destinations[route.type]?(route.value) else {
                    throw PreviewFailure("No navigationDestination matches \(type(of: route.value.base)).")
                }
                pagePath = pagePath.appending(.element(route))
                page = next
            } else if let next = context.nextPresentation() {
                presentation = next
                pagePath = pagePath.appending(.element(next.id))
                page = withPreviewEnvironment(next.environment, next.makeView)
            } else {
                break
            }
            coveredSubscriptions.append(contentsOf: lifecycleEffects[surroundingEffectCount...].filter {
                if case .receive = $0.2 { return true }
                return false
            })
        }

        lifecycleEffects.insert(contentsOf: coveredSubscriptions, at: surroundingEffectCount)
        navigationPages = (outerPages ?? []) + pageIDs + (navigationPages ?? [])
        let body = navigationFrame(child: displayed)
        let bar = context.bar
        let back = pop.map(NavigationLeadingButton.back) ?? leading
        let leadingButton = bar.backHidden && back?.isBack == true ? nil : back
        let items = try renderToolbar(bar)
        var children: [Element] = []
        if !bar.hidden {
            let header = navigationHeader(bar, items: items, at: pagePath, enabled: enabled, leading: leadingButton)
            if let header { children.append(header) }
            if let chrome = bar.chrome.last(where: { $0.search != nil }), let search = chrome.search {
                let field = renderNavigationSearch(search, chrome: chrome)
                children.append(.padding(top: 4, bottom: 8, leading: 12, trailing: 12, child: field))
            }
        }
        children.append(body)
        if let bottom = items[.bottom], !bottom.isEmpty {
            let row = Element.stack(axis: "horizontal", alignment: "center", spacing: 8, children: bottom)
            let background = id(for: ViewIdentity(path: pagePath.appending(.child(4)), type: Color.self))
            children.append(.background(id: background, rgba: [31, 40, 55, 255],
                                        child: navigationFrame(height: 44, child: row)))
        }
        return children.count == 1 ? body : .stack(axis: "vertical", alignment: "center", spacing: 0, children: children)
    }

    private mutating func renderToolbar(_ bar: NavigationBar) throws -> [ToolbarRegion: [Element]] {
        var regions: [ToolbarRegion: [Element]] = [:]
        for chrome in bar.chrome {
            for (index, item) in chrome.items.enumerated() {
                let region = item.placement.region
                if bar.hidden && region != .bottom { continue }
                let path = chrome.path.appending(.child(1)).appending(.child(index))
                let elements = try withPreviewEnvironment(chrome.environment) {
                    try renderStackChildren(item.wrapped, at: path, enabled: chrome.enabled, typography: chrome.typography)
                }
                regions[region, default: []].append(contentsOf: elements)
            }
        }
        return regions
    }

    private mutating func renderNavigationSearch(_ search: PreviewSearchField, chrome: NavigationChrome) -> Element {
        let path = chrome.path.appending(.child(1))
        let identity = ViewIdentity(path: path, type: TextField.self)
        let accessibilityID = id(for: ViewIdentity(path: path, type: PreviewSearchField.self))
        let field = withPreviewEnvironment(chrome.environment) {
            renderTextField(search.prompt, text: search.text, identity: identity, enabled: chrome.enabled,
                            typography: chrome.typography)
        }
        return .accessibility(id: accessibilityID, modifier: .traits(adding: AccessibilityTraits.isSearchField.rawValue, removing: 0),
                              child: field)
    }

    private mutating func navigationHeader(
        _ bar: NavigationBar, items: [ToolbarRegion: [Element]], at path: ViewPath, enabled: Bool,
        leading: NavigationLeadingButton?
    ) -> Element? {
        var left = items[.leading] ?? []
        var center = items[.center] ?? []
        var right = items[.trailing] ?? []
        let title = bar.title.flatMap { $0.isEmpty ? nil : $0 }
        guard title != nil || leading != nil || !left.isEmpty || !center.isEmpty || !right.isEmpty else { return nil }
        let largeTitle = bar.displayMode == .large && center.isEmpty
        if let title, !largeTitle, center.isEmpty {
            let titleID = id(for: ViewIdentity(path: path.appending(.child(2)), type: Text.self))
            center.append(.text(id: titleID, label: title, font: FontSpec(size: 17, name: nil, weight: 600)))
        }
        if let leading {
            let balancesBack = left.isEmpty && right.isEmpty
            let buttonPath = path.appending(.child(1))
            let buttonID = id(for: ViewIdentity(path: buttonPath, type: NavigationBar.self))
            if enabled { registerTap(buttonID, action: leading.action) }
            let glyphID = id(for: ViewIdentity(path: buttonPath.appending(.child(0)), type: Text.self))
            let glyph = Element.foreground(rgba: [104, 173, 255, 255],
                                            child: .text(id: glyphID, label: leading.glyph,
                                                         font: FontSpec(size: 32, name: nil, weight: 600)))
            left.insert(.buttonContent(id: buttonID, enabled: enabled, plain: true, accessibilityLabel: leading.label,
                                       child: navigationFrame(width: 44, height: 44, child: glyph)), at: 0)
            if balancesBack { right.append(navigationFrame(width: 44, height: 44, child: row([]))) }
        }

        func row(_ children: [Element]) -> Element {
            .stack(axis: "horizontal", alignment: "center", spacing: 6, children: children)
        }
        let strip = row([row(left), navigationFrame(child: row(center)), row(right)])
        var header = navigationFrame(height: 44, child: .padding(top: 0, bottom: 0, leading: 4, trailing: 4, child: strip))
        if largeTitle, let title {
            let titleID = id(for: ViewIdentity(path: path.appending(.child(2)), type: Text.self))
            let text = Element.text(id: titleID, label: title, font: FontSpec(size: 34, name: nil, weight: 700))
            let padded = Element.padding(top: 0, bottom: 0, leading: 16, trailing: 16, child: text)
            header = .stack(axis: "vertical", alignment: "start", spacing: 0, children: [
                header, navigationFrame(height: 52, horizontal: "start", child: padded)
            ])
        }
        let background = id(for: ViewIdentity(path: path.appending(.child(3)), type: Color.self))
        return .background(id: background, rgba: [31, 40, 55, 255], child: header)
    }

    private func navigationFrame(
        width: Double? = nil, height: Double? = nil, horizontal: String = "center", child: Element
    ) -> Element {
        func dimension(_ fixed: Double?) -> FrameDimension {
            FrameDimension(fixed: fixed, minimum: fixed == nil ? 0 : nil, ideal: nil,
                           maximum: fixed == nil ? .infinity : nil)
        }
        return .frame(spec: FrameSpec(horizontal: dimension(width), vertical: dimension(height),
                                      horizontalAlignment: horizontal, verticalAlignment: "center"), child: child)
    }

    private func renderImage(_ image: Image, id: UInt32, fontSize: Double) throws -> Element {
        let resource: String
        let pointSize: [Double]?
        let defaultTemplate: Bool
        switch image.source {
        case .systemName(let name):
            let symbol = PreviewSystemSymbol(rawValue: name) ?? .unknown
            resource = "SystemSymbols/\(symbol.rawValue).png"
            let defaultBodySize = 17.0
            let size = fontSize / defaultBodySize * Double(image.scale.pointSize)
            pointSize = [size, size]
            defaultTemplate = true
        case .filePath(let path):
            resource = try PreviewBitmaps.resource(path)
            pointSize = nil
            defaultTemplate = PreviewTemplateImages.contains(resource)
        default:
            throw PreviewFailure("Unsupported image source: \(image.source). Use a PNG or JPEG in Resources.")
        }
        let isTemplate = image.renderingModeOverride.map { $0 == .template } ?? defaultTemplate
        let templateForeground: [UInt8]? = if isTemplate {
            getCurrentEnvironment().colorScheme == .dark ? [255, 255, 255, 255] : [0, 0, 0, 255]
        } else {
            nil
        }
        let label: String? = if case .labeled(let text) = image.accessibility { text.content } else { nil }
        let element = Element.image(id: id, path: resource, resizable: image.isResizable,
                                    pointSize: pointSize, aspectRatio: nil, contentMode: nil,
                                    templateForeground: templateForeground, accessibilityLabel: label)
        if case .decorative = image.accessibility { return .accessibilityHidden(child: element) }
        return element
    }

    private mutating func renderButtonLabel(
        _ view: any View,
        id: UInt32,
        at path: ViewPath,
        enabled: Bool,
        typography: FontContext,
        chrome: ButtonChrome?,
        frame: FrameSpec? = nil,
        depth: Int = 0
    ) -> Element? {
        guard depth < 64 else { return nil }
        if let text = view as? Text {
            return .button(id: id, label: text.content, enabled: enabled, labelFrame: frame,
                           font: typography.spec, chrome: chrome)
        }
        let childPath = path.appending(.child(0))
        if let style = view as? any PreviewFontModifier {
            return renderButtonLabel(style.fontContent, id: id, at: childPath, enabled: enabled,
                                     typography: style.fontContext(typography), chrome: chrome,
                                     frame: frame, depth: depth + 1)
        }
        if let style = view as? any PreviewForeground {
            return renderButtonLabel(style.previewContent, id: id, at: childPath, enabled: enabled,
                                     typography: typography, chrome: chrome, frame: frame, depth: depth + 1).map {
                .foreground(rgba: style.previewColor.previewRGBA, child: $0)
            }
        }
        if let sized = view as? any PreviewFrame, frame == nil {
            return renderButtonLabel(sized.previewContent, id: id, at: childPath, enabled: enabled,
                                     typography: typography, chrome: chrome,
                                     frame: sized.previewFrame, depth: depth + 1)
        }
        // A shape inside the label frame needs the separate bounds of its child.
        if let modifier = view as? any PreviewContentShape, frame == nil,
           let spec = modifier.interactionShape,
           let child = renderButtonLabel(modifier.shapedContent, id: id, at: childPath, enabled: enabled,
                                         typography: typography, chrome: chrome, depth: depth + 1) {
            let shape = self.id(for: ViewIdentity(path: path, type: type(of: view)))
            return .contentShape(id: shape, spec: spec, child: child)
        }
        return nil
    }

    private mutating func renderStackChildren(
        _ content: any View, at path: ViewPath, enabled: Bool, typography: FontContext, list: ListRows? = nil
    ) throws -> [Element] {
        var elements: [Element] = []
        let containerPath = path
        let forBinding = scrollTargetLayout == true
        if forBinding { scrollTargetLayout = false }
        defer { if forBinding { scrollTargetLayout = true } }

        func append(_ children: [(path: ViewPath, view: any View)], at path: ViewPath) throws {
            for (relativePath, child) in children {
                let childPath = path + relativePath
                if let movable = child as? any PreviewMovableRows, let nested = stackElements(of: movable.moveContent) {
                    if let move = movable.moveRows, enabled, !measuring, nested.count > 1 {
                        try appendMovable(nested, at: childPath, move: move)
                    } else {
                        try append(nested, at: childPath)
                    }
                } else if let nested = stackElements(of: child) {
                    guard childPath.components.count < 64 else {
                        throw UnsupportedView(name: "view tree exceeds 64 levels")
                    }
                    // ForEach rows can contribute multiple siblings. Keep the row path as
                    // a prefix so state and controls stay attached to their original IDs.
                    try append(nested, at: childPath)
                } else if !(child is EmptyView) {
                    let element: Element
                    if let list {
                        element = try renderListRow(child, at: childPath, list: list,
                                                    enabled: enabled, typography: typography)
                    } else {
                        element = try render(child, at: childPath, enabled: enabled, typography: typography)
                    }
                    elements.append(markScrollChild(element, view: child, at: childPath,
                                                    in: containerPath, forBinding: forBinding))
                }
            }
        }

        func appendMovable(_ children: [(path: ViewPath, view: any View)], at path: ViewPath,
                           move: @escaping (IndexSet, Int) -> Void) throws {
            let group = id(for: ViewIdentity(path: path, type: PreviewMovableRows.self))
            let targets = children.map {
                id(for: ViewIdentity(path: path + $0.path, type: PreviewDropDestination.self))
            }
            let indices = Dictionary(targets.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { _, last in last })
            let environment = getCurrentEnvironment()
            for (index, row) in children.enumerated() {
                let rowPath = path + row.path
                let child: Element
                if let list {
                    child = try renderListRow(row.view, at: rowPath, list: list, enabled: enabled, typography: typography)
                } else {
                    child = try render(row.view, at: rowPath, enabled: enabled, typography: typography)
                }
                let grip = id(for: ViewIdentity(path: rowPath, type: PreviewMovableRows.self))
                controls[grip] = .gesture { event in
                    guard event.phase == .ended, let target = event.dropTarget, let slot = indices[target.id] else { return }
                    let insert = slot + (target.belowMidline ? 1 : 0)
                    guard insert != index, insert != index + 1 else { return }
                    withPreviewEnvironment(environment) { move(IndexSet(integer: index), insert) }
                }
                var arrows: [Element] = []
                for (ordinal, direction) in [-1, 1].enumerated() {
                    let action = id(for: ViewIdentity(path: rowPath.appending(.child(ordinal)), type: PreviewMovableRows.self))
                    let available = (0..<children.count).contains(index + direction)
                    if available {
                        let offset = direction < 0 ? index - 1 : index + 2
                        registerTap(action) { move(IndexSet(integer: index), offset) }
                    }
                    let title = "Move row \(index + 1) \(direction < 0 ? "earlier" : "later")"
                    arrows.append(.frame(spec: FrameSpec(horizontal: .init(fixed: 44), vertical: .init(fixed: 22),
                                                         horizontalAlignment: "center", verticalAlignment: "center"),
                                         child: .button(id: action, label: direction < 0 ? "↑" : "↓",
                                                        enabled: available, accessibilityLabel: title, plain: true)))
                }
                let handle = Element.gesture(id: grip, spec: .drag(minimumDistance: 5, dropGroup: group),
                                             priority: .high, blocksTouchScroll: true,
                                             child: .stack(axis: "vertical", alignment: "center", spacing: 0, children: arrows))
                let rowElement = Element.stack(axis: "horizontal", alignment: "center", spacing: 8,
                                               children: [.frame(spec: formWidth, child: child), handle])
                let target = Element.gesture(id: targets[index], spec: .dropTarget(group: group), priority: .passive, child: rowElement)
                elements.append(markScrollChild(target, view: row.view, at: rowPath, in: containerPath, forBinding: forBinding))
            }
        }

        try append(stackElements(of: content) ?? [(ViewPath([.child(0)]), content)], at: path)
        return elements
    }

    private mutating func renderChildren(_ children: [(path: ViewPath, view: any View)], at path: ViewPath,
                                         enabled: Bool, typography: FontContext) throws -> [Element] {
        let forBinding = scrollTargetLayout == true
        if forBinding { scrollTargetLayout = false }
        defer { if forBinding { scrollTargetLayout = true } }
        var elements: [Element] = []
        for (relativePath, child) in children {
            let childPath = path + relativePath
            let element = try render(child, at: childPath, enabled: enabled, typography: typography)
            elements.append(markScrollChild(element, view: child, at: childPath, in: path, forBinding: forBinding))
        }
        return elements
    }

    private mutating func markScrollChild(_ content: Element, view: any View, at path: ViewPath,
                                          in container: ViewPath, forBinding: Bool) -> Element {
        guard scrollTargets != nil else { return content }
        let unwrapped = (view as? AnyView)?.wrapped ?? view
        if forBinding, let explicit = unwrapped as? any PreviewExplicitIdentity {
            let key = explicit.explicitIdentity
            return markScrollTarget(content, key: key, at: path.appending(.explicit(key)), forBinding: true)
        }
        let row = path.components.indices.dropFirst(container.components.count).last {
            if case .element = path.components[$0] { return true }
            return false
        }
        guard let row, case .element(let id) = path.components[row] else { return content }
        let key = (id.base as? LazySectionItemID)?.element ?? id
        return markScrollTarget(content, key: key, at: ViewPath(Array(path.components[...row])), forBinding: forBinding)
    }

    private mutating func markScrollTarget(_ content: Element, key: AnyHashable, at path: ViewPath,
                                           forBinding: Bool) -> Element {
        guard let targets = scrollTargets, targets.hasReader || forBinding else { return content }
        let identity = ViewIdentity(path: path, type: ScrollTargetIdentity.self)
        let id = ids[identity] ?? id(for: identity)
        if targets.hasReader, targets.readerTargets[key] == nil { targets.readerTargets[key] = id }
        if forBinding, targets.bindingTargets[key] == nil { targets.bindingTargets[key] = id }
        return .scrollTarget(id: id, child: content)
    }

    private mutating func id(for identity: ViewIdentity) -> UInt32 {
        if let id = previousIDs[identity], ids[identity] == nil {
            ids[identity] = id
            return id
        }
        let id = Preview.allocateViewID()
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
