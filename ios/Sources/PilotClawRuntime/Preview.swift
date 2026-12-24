#if os(WASI)
import Foundation
import Synchronization
import WASILibc

package indirect enum Element: Encodable {
    case safeAreaRoot(child: Element)
    case ignoresSafeArea(container: Bool, keyboard: Bool, edges: [String], child: Element)
    case safeAreaInset(edge: String, alignment: String, spacing: Double, child: Element, inset: Element)
    case image(id: UInt32, path: String, resizable: Bool, pointSize: [Double]? = nil, aspectRatio: Double?,
               contentMode: String?, templateForeground: [UInt8]? = nil, accessibilityLabel: String? = nil)
    case shape(id: UInt32, spec: ShapeSpec, rgba: [UInt8]?, stroke: StrokeSpec?)
    case aspectRatio(ratio: Double?, contentMode: String, child: Element)
    case clip(id: UInt32? = nil, spec: ShapeSpec, affectsHitTesting: Bool = true, child: Element)
    case contentShape(id: UInt32, spec: ShapeSpec, child: Element)
    case accessibility(id: UInt32, modifier: AccessibilityModifier, child: Element)
    case accessibilityHidden(child: Element)
    case hitTestingDisabled(child: Element)
    case gesture(id: UInt32, spec: GestureSpec, priority: GesturePriority, blocksTouchScroll: Bool? = nil,
                 contextMenu: Bool? = nil, child: Element)
    case offset(x: Double, y: Double, child: Element)
    case transition(id: String, spec: TransitionSpec, child: Element)
    case opacity(id: UInt32, value: Double, child: Element)
    case animationScope(id: UInt32, revision: UInt32?, animation: AnimationSpec?, child: Element)
    case layer(front: Bool, horizontal: String, vertical: String, child: Element, decoration: Element)
    case canvas(id: UInt32, width: Double, height: Double, commands: [CanvasCommand])
    case color(id: UInt32, rgba: [UInt8])
    case foreground(rgba: [UInt8], child: Element)
    case background(id: UInt32, rgba: [UInt8], child: Element)
    case surface(id: UInt32, shape: ShapeSpec, style: SurfaceStyle, edges: [String], child: Element)
    case text(id: UInt32, label: String, ink: [UInt8]? = nil, font: FontSpec? = nil, layout: TextLayoutSpec? = nil, spans: [TextSpan]? = nil)
    case progress(id: UInt32, fraction: Double?, child: Element)
    case progressIndicator(id: UInt32, diameter: Double?, fraction: Double?, rgba: [UInt8])
    case button(id: UInt32, label: String, enabled: Bool, accessibilityLabel: String? = nil, labelFrame: FrameSpec? = nil,
                font: FontSpec? = nil, plain: Bool? = nil, chrome: ButtonChrome? = nil)
    case buttonContent(id: UInt32, enabled: Bool, plain: Bool, accessibilityLabel: String? = nil,
                       chrome: ButtonChrome? = nil, menuTrigger: Bool? = nil, child: Element)
    case grid(columns: [GridColumn], alignment: String, spacing: Double, children: [Element])
    case frame(spec: FrameSpec, child: Element)
    case geometryReader(id: UInt32, children: [Element])
    case presentationAnchor(id: UInt32, child: Element)
    case fixedSize(horizontal: Bool, vertical: Bool, child: Element)
    case spacer(minLength: Int?)
    case divider(id: UInt32, thickness: Double, rgba: [UInt8])
    case toggle(id: UInt32, label: String, checked: Bool, enabled: Bool, accessibilityLabel: String? = nil, font: FontSpec? = nil)
    case textField(id: UInt32, label: String, value: String, enabled: Bool, accessibilityLabel: String? = nil,
                   font: FontSpec? = nil, secure: Bool? = nil, input: TextInputOptions? = nil, inputFocus: InputFocus? = nil)
    case textEditor(id: UInt32, value: String, enabled: Bool, inputFocus: InputFocus? = nil)
    case picker(id: UInt32, label: String, options: [String], selected: Int, enabled: Bool)
    case slider(id: UInt32, range: SliderRange, enabled: Bool, accessibilityLabel: String?, native: Bool? = nil,
                tint: [UInt8]? = nil)
    case pickerInput(id: UInt32, label: String, picker: PickerInput, enabled: Bool)
    case stack(axis: String, alignment: String, spacing: Double?, children: [Element])
    case zStack(horizontal: String, vertical: String, children: [Element])
    case padding(top: Int, bottom: Int, leading: Int, trailing: Int, child: Element)
    case scroll(id: UInt32, axis: String, position: ScrollPosition? = nil, hosted: HostedScrollState? = nil,
                listGestures: ListGestures? = nil, scrollEnabled: Bool? = nil, child: Element)
    case scrollTarget(id: UInt32, child: Element)
    case fill(id: UInt32, rgba: [UInt8])
    case positioned(width: Double, height: Double, children: [PositionedElement])
    case uiView(id: UInt32, width: Double, height: Double, flexible: Bool, child: Element)
    case webView(id: UInt32, document: WebDocument)
}

package enum SurfaceStyle: Encodable {
    case material(rgba: [UInt8])
    case glass(dark: Bool, clear: Bool, tint: [UInt8]?)
}

package enum ButtonChrome: String, Encodable {
    case bordered, borderedProminent
}

package struct ListGestures: Encodable {
    let swipe: Bool
    let refresh: Bool

    package init(swipe: Bool, refresh: Bool) {
        self.swipe = swipe
        self.refresh = refresh
    }
}

package enum AccessibilityModifier: Encodable, Sendable {
    case label(value: String)
    case identifier(value: String)
    case traits(adding: UInt16, removing: UInt16)
    case children(behavior: AccessibilityGrouping)

    package static let searchField = Self.traits(adding: 1 << 4, removing: 0)
}

package enum AccessibilityGrouping: String, Encodable, Hashable, Sendable {
    case combine, contain, ignore
}

package struct ScrollPosition: Encodable {
    package let revision: UInt32
    let x: Double
    let y: Double
    let animated: Bool?
    let snapInterval: Double?

    package init(revision: UInt32, offset: CGPoint, animated: Bool, snapInterval: Double? = nil) {
        self.revision = revision
        x = offset.x
        y = offset.y
        self.animated = animated ? true : nil
        self.snapInterval = snapInterval
    }
}

// A frame-local value finalized after representable updates and UIKit layout callbacks.
package final class HostedScrollState: Encodable {
    package var enabled: Bool
    package var position: ScrollPosition
    package var request: UInt32?

    package init(enabled: Bool, position: ScrollPosition) {
        self.enabled = enabled
        self.position = position
    }
}

package struct TextLayoutSpec: Encodable {
    let lineLimit: Int?

    package init(lineLimit: Int?) {
        self.lineLimit = lineLimit
    }
}

package struct TextSpan: Encodable {
    let text: String
    let font: FontSpec?

    package init(text: String, font: FontSpec?) {
        self.text = text
        self.font = font
    }
}

package struct GridColumn: Encodable {
    let kind: String
    let minimum: Double
    let maximum: Double?
    let spacing: Double
    let horizontal: String
    let vertical: String

    package init(kind: String, minimum: Double, maximum: Double?, spacing: Double,
                 horizontal: String, vertical: String) {
        self.kind = kind
        self.minimum = minimum
        self.maximum = maximum == .infinity ? nil : maximum
        self.spacing = spacing
        self.horizontal = horizontal
        self.vertical = vertical
    }
}

package struct TextInputOptions: Encodable {
    let inputMode: String?
    let enterKeyHint: String?
    let submitAction: UInt32?

    package init(inputMode: String?, enterKeyHint: String?, submitAction: UInt32?) {
        self.inputMode = inputMode
        self.enterKeyHint = enterKeyHint
        self.submitAction = submitAction
    }
}

package struct FontSpec: Encodable {
    package let size: Double
    let name: String?
    let weight: UInt16?
    let cascade: [String?]?

    package init(size: Double, name: String?, weight: UInt16?, cascade: [String?] = []) {
        self.size = size
        self.name = name
        self.weight = weight
        self.cascade = cascade.isEmpty ? nil : cascade
    }
}

package struct ShapeSpec: Encodable {
    let radius: Double
    let continuous: Bool
    let isCircle: Bool
    let topCornersOnly: Bool?

    package init(radius: Double = 0, continuous: Bool = false, isCircle: Bool = false, topCornersOnly: Bool? = nil) {
        self.radius = radius
        self.continuous = continuous
        self.isCircle = isCircle
        self.topCornersOnly = topCornersOnly
    }
}

package struct AnimationSpec: Encodable {
    package enum Curve: String, Encodable {
        case linear, easeIn, easeOut, easeInOut
    }

    let curve: Curve
    let duration: Double

    package init(curve: Curve, duration: Double) {
        self.curve = curve
        self.duration = duration
    }
}

package struct TransitionSpec: Encodable {
    package let x: Int
    package let y: Int
    package let fades: Bool

    package init(x: Int, y: Int, fades: Bool) {
        self.x = x
        self.y = y
        self.fades = fades
    }
}

package struct StrokeSpec: Encodable {
    let width: Double
    let inset: Bool
    let cap: String
    let join: String
    let dash: [Double]
    let phase: Double

    package init(width: Double, inset: Bool, cap: String, join: String, dash: [Double], phase: Double) {
        self.width = width
        self.inset = inset
        self.cap = cap
        self.join = join
        self.dash = dash
        self.phase = phase
    }
}

package struct FrameSpec: Encodable {
    let horizontal: FrameDimension
    let vertical: FrameDimension
    let horizontalAlignment: String
    let verticalAlignment: String

    package init(horizontal: FrameDimension, vertical: FrameDimension, horizontalAlignment: String, verticalAlignment: String) {
        self.horizontal = horizontal
        self.vertical = vertical
        self.horizontalAlignment = horizontalAlignment
        self.verticalAlignment = verticalAlignment
    }
}

package struct FrameDimension: Encodable {
    let fixed: Double?
    let minimum: Double?
    let ideal: Double?
    let maximum: Double?
    let unbounded: Bool

    package init(fixed: Double? = nil, minimum: Double? = nil, ideal: Double? = nil, maximum: Double? = nil) {
        self.fixed = fixed
        self.minimum = minimum
        self.ideal = ideal
        self.maximum = maximum == .infinity ? nil : maximum
        self.unbounded = maximum == .infinity
    }
}

package struct PositionedElement: Encodable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double
    let element: Element

    package init(frame: CGRect, element: Element) {
        x = frame.origin.x
        y = frame.origin.y
        width = frame.width
        height = frame.height
        self.element = element
    }
}

package enum Control {
    case tap(@MainActor () -> Void)
    case edit(@MainActor (String) -> Void)
    case focus(@MainActor (Bool) -> Void)
    case slider(@MainActor (SliderEvent) -> Void)
    case scroll(@MainActor (UInt32, CGPoint, Bool) -> Bool)
    case gesture(@MainActor (GestureEvent) -> Void)
    case drop(@MainActor (Any?) -> Bool, @MainActor (Bool) -> Void, @MainActor (Any, CGPoint) -> Bool)
    case web(@MainActor (WebEvent) -> Void)
}

package struct InputFocus: Encodable {
    let id: UInt32
    let focused: Bool
    let keepsFocusOnPointerTap: Bool?

    package init(id: UInt32, focused: Bool, keepsFocusOnPointerTap: Bool? = nil) {
        self.id = id
        self.focused = focused
        self.keepsFocusOnPointerTap = keepsFocusOnPointerTap
    }
}

package struct SliderRange: Encodable {
    let minimum: Double
    let maximum: Double
    let value: Double
    let step: Double?

    package init(minimum: Float, maximum: Float, value: Float) {
        self.init(minimum: Double(minimum), maximum: Double(maximum), value: Double(value))
    }

    package init(minimum: Double, maximum: Double, value: Double, step: Double? = nil) {
        self.minimum = minimum
        self.maximum = maximum
        self.value = value
        self.step = step
    }
}

package struct PickerInput: Encodable {
    package enum Kind: String, Encodable {
        case date, time, dateTime = "datetime-local", color
    }

    package let kind: Kind
    let value: String
    let minimum: String?
    let maximum: String?

    package init(kind: Kind, value: String, minimum: String? = nil, maximum: String? = nil) {
        self.kind = kind
        self.value = value
        self.minimum = minimum
        self.maximum = maximum
    }
}

package struct SliderEvent: Decodable {
    package enum Kind: String, Decodable {
        case begin, move, end, cancel, set, increment, decrement, minimum, maximum
    }

    package let kind: Kind
    package let position: Double?
    let resync: Bool?
}

@c(pilotclaw_app_slider)
public func sliderApp(_ id: UInt32, _ length: UInt32) -> Int32 {
    MainActor.assumeIsolated {
        guard case .slider(let action) = Preview.controls[id], length <= 256 else { return 0 }
        do {
            guard let bytes = try readInput(length: Int(length)) else {
                return Preview.failure("Incomplete slider event.")
            }
            let event = try JSONDecoder().decode(SliderEvent.self, from: bytes)
            action(event)
            return Preview.publish(onlyIfChanged: event.resync != true)
        } catch {
            return Preview.failure("Invalid slider event: \(error)")
        }
    }
}

package enum GesturePriority: String, Encodable {
    case normal, high, simultaneous, passive
}

package enum GestureSpec: Encodable {
    case drag(minimumDistance: Double, dropGroup: UInt32? = nil)
    case dropTarget(group: UInt32)
    case tap(count: Int)
    case swipe(directions: UInt8)
    case rowSwipe(scrollID: UInt32, left: Bool, right: Bool)
    case pullToRefresh(scrollID: UInt32)
    case longPress(minimumDuration: Double, maximumDistance: Double, reportsPressing: Bool,
                   reportsMovement: Bool? = nil, dropGroup: UInt32? = nil)
    case magnify(minimumScaleDelta: Double)
    case rotate(minimumAngleDelta: Double)

    var isValid: Bool {
        func nonnegative(_ value: Double) -> Bool { value.isFinite && value >= 0 }
        switch self {
        case .drag(let distance, _): return nonnegative(distance)
        case .dropTarget: return true
        case .tap(let count): return count > 0 && count <= Int(Int32.max)
        case .swipe(let directions): return (1...15).contains(directions)
        case .rowSwipe, .pullToRefresh: return true
        case .longPress(let duration, let distance, _, _, _): return nonnegative(duration) && nonnegative(distance)
        case .magnify(let delta), .rotate(let delta): return nonnegative(delta)
        }
    }
}

package struct GestureEvent: Decodable {
    package enum Phase: String, Decodable {
        case began, changed, recognized, ended, released, cancelled
    }

    package let phase: Phase
    package let startX: Double
    package let startY: Double
    package let x: Double
    package let y: Double
    package let left: Double
    package let top: Double
    package let width: Double
    package let height: Double
    package let time: Double
    package let velocityX: Double
    package let velocityY: Double
    package let scale: Double
    package let rotation: Double
    package let scalarVelocity: Double
    package let dropTarget: DropTarget?

    package struct DropTarget: Decodable {
        package let id: UInt32
        package let x: Double
        package let y: Double
        package let belowMidline: Bool
    }

    package var startLocation: CGPoint { CGPoint(x: startX - left, y: startY - top) }
    package var location: CGPoint { CGPoint(x: x - left, y: y - top) }
}

@c(pilotclaw_app_gesture)
public func gestureApp(_ id: UInt32, _ length: UInt32) -> Int32 {
    MainActor.assumeIsolated {
        guard case .gesture(let action) = Preview.controls[id], length <= 1024 else { return 0 }
        do {
            guard let bytes = try readInput(length: Int(length)) else {
                return Preview.failure("Incomplete gesture event.")
            }
            let value = try JSONDecoder().decode(GestureEvent.self, from: bytes)
            action(value)
            return Preview.publish(onlyIfChanged: value.phase == .changed)
        } catch {
            return Preview.failure("Invalid gesture event: \(error)")
        }
    }
}

package func validatePreviewGesture(_ spec: GestureSpec) throws {
    guard spec.isValid else { throw PreviewFailure("Invalid gesture thresholds or tap count.") }
}

package struct WebDocument: Encodable {
    package let generation: UInt32
    package let html: String
    package let baseURL: String?
    package let scrollEnabled: Bool
    package let scrollPosition: ScrollPosition
    package let scripts: [WebScript]
    package let handlers: [String: [String]]
    package let calls: [WebCall]

    package init(generation: UInt32, html: String, baseURL: String?, scrollEnabled: Bool,
                 scrollPosition: ScrollPosition,
                 scripts: [WebScript], handlers: [String: [String]], calls: [WebCall]) {
        self.generation = generation
        self.html = html
        self.baseURL = baseURL
        self.scrollEnabled = scrollEnabled
        self.scrollPosition = scrollPosition
        self.scripts = scripts
        self.handlers = handlers
        self.calls = calls
    }
}

package struct WebScript: Encodable, Sendable {
    package let source: String
    package let world: String
    package let atStart: Bool
    package init(source: String, world: String, atStart: Bool) {
        self.source = source
        self.world = world
        self.atStart = atStart
    }
}

package struct WebCall: Encodable {
    package let id: UInt32
    package let source: String
    package let world: String
    package let arguments: String
    package init(id: UInt32, source: String, world: String, arguments: String) {
        self.id = id
        self.source = source
        self.world = world
        self.arguments = arguments
    }
}

package struct WebEvent: Decodable {
    package struct Scroll: Decodable {
        package let revision: UInt32
        package let x: Double
        package let y: Double
        package let programmatic: Bool
        package let finished: Bool
    }

    package let generation: UInt32
    package let kind: String
    package let world: String?
    package let name: String?
    package let body: String?
    package let callID: UInt32?
    package let error: String?
    package let scroll: Scroll?
}

package struct PresentationOverlay: Encodable {
    package enum Role: String, Encodable {
        case alertdialog, dialog, menu
    }

    let id: UInt32
    let role: Role
    let label: String
    let cancel: UInt32
    let preferredFocus: UInt32?
    let outside: OverlayBounds?

    package init(id: UInt32, role: Role, label: String, cancel: UInt32, preferredFocus: UInt32?, outside: CGRect?) {
        self.id = id
        self.role = role
        self.label = label
        self.cancel = cancel
        self.preferredFocus = preferredFocus
        self.outside = outside.map { OverlayBounds(left: $0.minX, top: $0.minY, right: $0.maxX, bottom: $0.maxY) }
    }
}

struct OverlayBounds: Encodable {
    let left: Double
    let top: Double
    let right: Double
    let bottom: Double
}

package struct Screen {
    let title: String
    package let root: Element
    package let controls: [UInt32: Control]
    let navigationPages: [UInt32]?
    let presentationOverlay: PresentationOverlay?
    package let animation: AnimationSpec?
    package let needsLayoutFeedback: Bool
    package let didPublish: (@MainActor (_ published: Bool) -> Void)?

    package init(
        title: String, root: Element, controls: [UInt32: Control],
        navigationPages: [UInt32]? = nil, presentationOverlay: PresentationOverlay? = nil,
        animation: AnimationSpec? = nil, needsLayoutFeedback: Bool = false,
        didPublish: (@MainActor (_ published: Bool) -> Void)? = nil
    ) {
        self.title = title
        self.root = root
        self.controls = controls
        self.navigationPages = navigationPages
        self.presentationOverlay = presentationOverlay
        self.animation = animation
        self.needsLayoutFeedback = needsLayoutFeedback
        self.didPublish = didPublish
    }
}

package struct PreviewFailure: Error, CustomStringConvertible {
    package let description: String

    package init(_ description: String) {
        self.description = description
    }
}

package struct NamedImage: Decodable, Sendable {
    package let path: String
    package let width: Double
    package let height: Double
    package let scale: Double?
    fileprivate let variants: [NamedImage]?

    fileprivate func variant(for displayScale: Double) -> NamedImage? {
        guard let variants else { return nil }
        let ascendingScale: (NamedImage, NamedImage) -> Bool = { ($0.scale ?? 1) < ($1.scale ?? 1) }
        return variants.filter { ($0.scale ?? 1) >= displayScale }.min(by: ascendingScale)
            ?? variants.max(by: ascendingScale)
    }
}

package enum PreviewAssets {
    private struct Catalog: Decodable, Sendable {
        let names: [String: NamedImage]
        let colors: [String: NamedColor]?
    }

    private struct ImageIndex: Decodable, Sendable {
        let app: Catalog
        let bundles: [String: Catalog]
        let templateImages: Set<String>?
        let fontNames: Set<String>?
        let systemSymbolSizes: [String: [Double]]?

        private enum CodingKeys: String, CodingKey { case bundles, fontNames, templateImages, systemSymbolSizes }

        init(from decoder: any Decoder) throws {
            app = try Catalog(from: decoder)
            let container = try decoder.container(keyedBy: CodingKeys.self)
            bundles = try container.decodeIfPresent([String: Catalog].self, forKey: .bundles) ?? [:]
            fontNames = try container.decodeIfPresent(Set<String>.self, forKey: .fontNames)
            templateImages = try container.decodeIfPresent(Set<String>.self, forKey: .templateImages)
            systemSymbolSizes = try container.decodeIfPresent([String: [Double]].self, forKey: .systemSymbolSizes)
        }

        func catalog(in directory: String) -> Catalog? {
            directory.isEmpty ? app : bundles[directory]
        }
    }

    private static let decoded = Mutex<ImageIndex?>(nil)
    private static let appPrefix = "Resources/"
    private static let bundlePrefix = "pilotclaw:bundle/"

    private static func directory(for bundle: Bundle?) -> String? {
        guard let bundle else { return "" }
        let root = Bundle.main.bundleURL.standardizedFileURL.pathComponents
        let path = bundle.bundleURL.standardizedFileURL.pathComponents
        if path == root { return "" }
        guard path.count == root.count + 1, path.starts(with: root) else { return nil }
        return path.last
    }

    private static func image(named name: String, directory: String) -> NamedImage? {
        decoded.withLock { $0?.catalog(in: directory)?.names[name] }
    }

    package static func image(named name: String, in bundle: Bundle?) -> NamedImage? {
        guard let directory = directory(for: bundle),
              let image = image(named: name, directory: directory) else { return nil }
        return image.variant(for: PreviewPreferences.displayScale) ?? image
    }

    package static func imageReference(named name: String, in bundle: Bundle?) -> String {
        guard let directory = directory(for: bundle) else { return "\(bundlePrefix)/\(name)" }
        return directory.isEmpty ? appPrefix + name : "\(bundlePrefix)\(directory)/\(name)"
    }

    static func resource(_ path: String) -> String {
        let scale = PreviewPreferences.displayScale
        if path.hasPrefix(appPrefix) {
            let image = image(named: String(path.dropFirst(appPrefix.count)), directory: "")
            return image?.variant(for: scale)?.path ?? path
        }
        guard path.hasPrefix(bundlePrefix) else { return path }
        let parts = path.dropFirst(bundlePrefix.count).split(separator: "/", maxSplits: 1,
                                                            omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty else { return path }
        let image = image(named: String(parts[1]), directory: String(parts[0]))
        return image?.variant(for: scale)?.path ?? path
    }

    static var layoutSizes: [String: [Double]] {
        let scale = PreviewPreferences.displayScale
        return decoded.withLock { index in
            guard let index else { return [:] }
            var sizes = index.systemSymbolSizes ?? [:]
            func add(_ catalog: Catalog, prefix: String) {
                for (name, image) in catalog.names {
                    let selected = image.variant(for: scale) ?? image
                    sizes[prefix + name] = [selected.width, selected.height]
                    sizes[image.path] = [image.width, image.height]
                    for variant in image.variants ?? [] {
                        sizes[variant.path] = [variant.width, variant.height]
                    }
                }
            }
            add(index.app, prefix: appPrefix)
            for (directory, bundle) in index.bundles {
                add(bundle, prefix: bundlePrefix + directory + "/")
            }
            return sizes
        }
    }

    fileprivate static func configure(_ input: Data) throws {
        let images = try JSONDecoder().decode(ImageIndex.self, from: input)
        decoded.withLock { $0 = images }
        PreviewTemplateImages.resources.withLock { $0 = images.templateImages ?? [] }
        PreviewFonts.names.withLock { $0 = images.fontNames ?? [] }
    }

    package struct NamedColor: Decodable, Sendable {
        private let light: [UInt8]
        private let dark: [UInt8]

        package func rgba(darkAppearance: Bool) -> SIMD4<UInt8>? {
            let components = darkAppearance ? dark : light
            guard components.count == 4 else { return nil }
            return SIMD4(components[0], components[1], components[2], components[3])
        }
    }

    package static func color(named name: String, in bundle: Bundle?) -> NamedColor? {
        guard let directory = directory(for: bundle) else { return nil }
        return decoded.withLock { $0?.catalog(in: directory)?.colors?[name] }
    }
}

package enum PreviewTemplateImages {
    fileprivate static let resources = Mutex<Set<String>>([])

    package static func contains(_ path: String) -> Bool {
        resources.withLock { $0.contains(path) }
    }
}

package enum PreviewFonts {
    fileprivate static let names = Mutex<Set<String>>([])

    package static func contains(_ name: String) -> Bool {
        names.withLock { $0.contains(name) }
    }
}

@MainActor
package enum Preview {
    private struct EmbeddedContent {
        let hasUIViews: Bool
        let animation: AnimationSpec?
        let didPublish: @MainActor (Bool) -> Void
        let didUnmount: @MainActor () -> Void
    }

    private static var embedded: [UInt32: EmbeddedContent] = [:]
    private static var nextEmbedded: [UInt32: EmbeddedContent] = [:]
    private static var nextViewID: UInt32 = 1
    // The renderer acknowledges all completions through the last ID in its committed frame.
    private static var motionCompletions: [(id: UInt32, completion: () -> Void)] = []

    package static func afterMotion(_ completion: @escaping () -> Void) {
        motionCompletions.append((allocateViewID(), completion))
    }

    fileprivate static func finishMotion(through id: UInt32) -> Bool {
        guard let end = motionCompletions.lastIndex(where: { $0.id <= id }) else { return false }
        let ready = Array(motionCompletions[...end])
        motionCompletions.removeFirst(ready.count)
        for entry in ready { entry.completion() }
        return true
    }
    private static var uiViewProposals: [UInt32: UIViewProposal] = [:]
    private static var geometry: [UInt32: PreviewGeometry] = [:]
    package private(set) static var hostedViewLayouts: [HostedViewLayout] = []
    private nonisolated static let openURLs = Mutex<[String]>([])
    package static var viewportSize: CGSize { viewport }

    package nonisolated static func openURL(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), ["http", "https", "mailto", "tel"].contains(scheme) else { return }
        openURLs.withLock { $0.append(url.absoluteString) }
    }

    package static func allocateViewID() -> UInt32 {
        let id = nextViewID
        nextViewID += 1
        return id
    }

    package static func uiViewProposal(_ id: UInt32) -> UIViewProposal? {
        uiViewProposals[id]
    }

    package static func stageEmbedded(
        _ id: UInt32, hasUIViews: Bool, animation: AnimationSpec?,
        didPublish: @escaping @MainActor (Bool) -> Void, didUnmount: @escaping @MainActor () -> Void
    ) {
        nextEmbedded[id] = EmbeddedContent(hasUIViews: hasUIViews, animation: animation,
                                           didPublish: didPublish, didUnmount: didUnmount)
    }

    package static func geometry(_ id: UInt32) -> PreviewGeometry? {
        geometry[id]
    }

    fileprivate static func publish(with feedback: LayoutFeedback) -> Int32 {
        uiViewProposals = Dictionary(feedback.uiViews.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        geometry = Dictionary(feedback.geometry.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        hostedViewLayouts = feedback.hostedViews
        return publish()
    }
    private static var render: (@MainActor (CGSize) throws -> Screen)?
    fileprivate static var viewport = CGSize.zero
    fileprivate static var controls: [UInt32: Control] = [:]
    private static var dragSource: UInt32?
    private static var dragValue: Any?
    private static var hoveredDrop: UInt32?

    package static func receiveLocalDrop(_ event: GestureEvent, source: UInt32, value: () -> Any) {
        if event.phase == .cancelled {
            if dragSource == source { resetLocalDrop() }
            return
        }
        guard event.phase == .recognized || event.phase == .changed || event.phase == .released || event.phase == .ended else { return }
        if dragSource != source {
            guard event.phase == .recognized || event.phase == .changed else { return }
            resetLocalDrop()
            dragSource = source
            dragValue = value()
        }
        guard let dragValue else { return }
        let hit = event.dropTarget.flatMap { target -> GestureEvent.DropTarget? in
            guard case .drop(let accepts, _, _) = controls[target.id], accepts(dragValue) else { return nil }
            return target
        }
        if hoveredDrop != hit?.id {
            if let hoveredDrop, case .drop(_, let changed, _) = controls[hoveredDrop] { changed(false) }
            hoveredDrop = hit?.id
            if let hit, case .drop(_, let changed, _) = controls[hit.id] { changed(true) }
        }
        if event.phase == .released || event.phase == .ended {
            if let hit, case .drop(_, _, let apply) = controls[hit.id] {
                _ = apply(dragValue, CGPoint(x: hit.x, y: hit.y))
            }
            resetLocalDrop()
        }
    }

    private static func resetLocalDrop() {
        let target = hoveredDrop
        hoveredDrop = nil
        dragSource = nil
        dragValue = nil
        if let target, case .drop(_, let changed, _) = controls[target] { changed(false) }
    }
    fileprivate static var focusedInput: (id: UInt32, update: @MainActor (Bool) -> Void)?
    private static var lastPublished: Data?
    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()

    package static func open(_ render: @escaping @MainActor (CGSize) throws -> Screen) {
        resetLocalDrop()
        for content in embedded.values { content.didUnmount() }
        embedded = [:]
        self.render = render
        controls = [:]
        focusedInput = nil
        uiViewProposals = [:]
        geometry = [:]
        hostedViewLayouts = []
        openURLs.withLock { $0.removeAll() }
        lastPublished = nil
        motionCompletions.removeAll()
    }

    fileprivate static func publish(onlyIfChanged: Bool = false) -> Int32 {
        do {
            nextEmbedded.removeAll(keepingCapacity: true)
            defer { nextEmbedded.removeAll(keepingCapacity: true) }
            guard let render else { throw PreviewFailure("The app did not open a window.") }
            PreviewRemoteImages.beginFrame()
            PreviewBitmaps.beginFrame()
            let screen = try render(viewport)
            if let dragSource, screen.controls[dragSource] == nil {
                resetLocalDrop()
                return publish(onlyIfChanged: onlyIfChanged)
            }
            let bitmaps = PreviewBitmaps.finishFrame()
            var frame = Frame(title: screen.title, root: screen.root, navigationPages: screen.navigationPages,
                              presentationOverlay: screen.presentationOverlay)
            if screen.needsLayoutFeedback || nextEmbedded.values.contains(where: \.hasUIViews) {
                frame.needsLayoutFeedback = true
            }
            frame.remoteImages = PreviewRemoteImages.finishFrame()
            frame.bitmapIDs = bitmaps.ids
            frame.httpRequests = PreviewHTTP.requests()
            frame.motionCompletion = motionCompletions.last?.id
            frame.openURLs = openURLs.withLock { urls in
                guard !urls.isEmpty else { return nil }
                let pending = urls
                urls.removeAll()
                return pending
            }
            let data = try encoder.encode(frame)
            let published = !onlyIfChanged || data != lastPublished
            if published {
                frame.animation = screen.animation ?? nextEmbedded.keys.sorted().lazy.compactMap { nextEmbedded[$0]?.animation }.first
                frame.bitmapUploads = bitmaps.uploads
                let message = frame.animation == nil && frame.bitmapUploads == nil ? data : try encoder.encode(frame)
                guard send(message) else { return -1 }
                lastPublished = data
            }
            controls = screen.controls
            for (id, content) in embedded where nextEmbedded[id] == nil { content.didUnmount() }
            embedded = nextEmbedded
            screen.didPublish?(published)
            for content in embedded.values { content.didPublish(published) }
            return 0
        } catch {
            return failure(String(describing: error))
        }
    }

    fileprivate static func failure(_ message: String) -> Int32 {
        if let data = try? encoder.encode(Frame(error: message)) {
            _ = send(data)
        }
        return -1
    }

    private static func send(_ data: Data) -> Bool {
        print("\nPILOTCLAW_FRAME \(String(decoding: data, as: UTF8.self))")
        return fflush(nil) == 0
    }
}

private struct Frame: Encodable {
    var title: String?
    var root: Element?
    var navigationPages: [UInt32]?
    var presentationOverlay: PresentationOverlay?
    var needsLayoutFeedback: Bool?
    var error: String?
    var animation: AnimationSpec?
    var remoteImages: [RemoteImageRequest]?
    var bitmapIDs: [UInt32]?
    var bitmapUploads: [BitmapUpload]?
    var httpRequests: [HTTPRequest]?
    var openURLs: [String]?
    var motionCompletion: UInt32?
}

@c(pilotclaw_app_web_event)
public func webAppEvent(_ id: UInt32, _ length: UInt32) -> Int32 {
    MainActor.assumeIsolated {
        guard case .web(let action) = Preview.controls[id], length <= 1_048_576 else { return 0 }
        do {
            guard let length = Int(exactly: length), let bytes = try readInput(length: length) else {
                return Preview.failure("Incomplete web view event.")
            }
            action(try JSONDecoder().decode(WebEvent.self, from: bytes))
            return Preview.publish(onlyIfChanged: true)
        } catch {
            return Preview.failure("Invalid web view event: \(error)")
        }
    }
}

package struct UIViewProposal: Decodable {
    let id: UInt32
    package let width: Double?
    package let height: Double?
}

package struct HostedViewLayout: Decodable {
    package struct ScrollTarget: Decodable {
        private struct Bounds: Decodable {
            let left: Double
            let top: Double
            let right: Double
            let bottom: Double
        }

        package let id: UInt32
        private let bounds: Bounds

        package var frame: CGRect {
            CGRect(x: bounds.left, y: bounds.top, width: bounds.right - bounds.left, height: bounds.bottom - bounds.top)
        }
    }

    package let id: UInt32
    package let parent: UInt32?
    private let x: Double
    private let y: Double
    private let width: Double
    private let height: Double
    private let contentSize: [Double]?
    package let scrollRequest: UInt32?
    package let scrollTargets: [ScrollTarget]?

    package var frame: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    package var scrollContentSize: CGSize? {
        guard let contentSize, contentSize.count == 2 else { return nil }
        return CGSize(width: contentSize[0], height: contentSize[1])
    }
}

package struct PreviewGeometry: Decodable {
    package struct Insets: Decodable {
        package let top: Double
        package let leading: Double
        package let bottom: Double
        package let trailing: Double
    }

    fileprivate let id: UInt32
    private let x: Double
    private let y: Double
    private let width: Double
    private let height: Double
    package let safeAreaInsets: Insets

    package var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

private struct LayoutFeedback: Decodable {
    let uiViews: [UIViewProposal]
    let geometry: [PreviewGeometry]
    let hostedViews: [HostedViewLayout]
}

@c(pilotclaw_app_layout_views)
public func layoutAppViews(_ length: UInt32) -> Int32 {
    MainActor.assumeIsolated {
        do {
            guard let length = Int(exactly: length), let bytes = try readInput(length: length) else {
                return Preview.failure("Incomplete view layout feedback.")
            }
            return Preview.publish(with: try JSONDecoder().decode(LayoutFeedback.self, from: bytes))
        } catch {
            return Preview.failure("Invalid view layout feedback: \(error)")
        }
    }
}

// The single-threaded WASIp1 host calls these synchronously on the same executor as the app entry point.
@c(pilotclaw_app_set_images)
public func configureAppImages(_ length: UInt32) -> Int32 {
    MainActor.assumeIsolated {
        do {
            guard let length = Int(exactly: length),
                  let bytes = try readInput(length: length) else {
                return Preview.failure("Incomplete bundled image index.")
            }
            try PreviewAssets.configure(bytes)
            return 0
        } catch {
            return Preview.failure("Could not configure bundled images: \(error)")
        }
    }
}

@c(pilotclaw_app_mount)
public func mountApp(_ width: UInt32, _ height: UInt32) -> Int32 {
    MainActor.assumeIsolated {
        guard width > 0, height > 0 else {
            return Preview.failure("The preview viewport must have a positive size.")
        }
        Preview.viewport = CGSize(width: Double(width), height: Double(height))
        return Preview.publish()
    }
}

@c(pilotclaw_app_refresh)
public func refreshApp() -> Int32 {
    MainActor.assumeIsolated {
        guard Preview.viewport.width > 0 else { return 0 }
        return Preview.publish(onlyIfChanged: true)
    }
}

@c(pilotclaw_app_record_scroll)
public func recordScrollApp(_ id: UInt32, _ revision: UInt32, _ x: Double, _ y: Double, _ finished: Int32) -> Int32 {
    MainActor.assumeIsolated {
        if x.isFinite, y.isFinite, case .scroll(let action) = Preview.controls[id],
           action(revision, CGPoint(x: x, y: y), finished != 0) {
            return Preview.publish(onlyIfChanged: true)
        }
        return 0
    }
}

@c(pilotclaw_app_finish_motion)
public func finishAppMotion(_ id: UInt32) -> Int32 {
    MainActor.assumeIsolated {
        Preview.finishMotion(through: id) ? Preview.publish(onlyIfChanged: true) : 0
    }
}

@c(pilotclaw_app_tap)
public func tapApp(_ id: UInt32) -> Int32 {
    MainActor.assumeIsolated {
        guard case .tap(let action) = Preview.controls[id] else {
            return Preview.failure("No enabled button or toggle for node \(id).")
        }
        action()
        return Preview.publish()
    }
}

@c(pilotclaw_app_edit)
public func editApp(_ id: UInt32, _ length: Int32) -> Int32 {
    MainActor.assumeIsolated {
        guard case .edit(let action) = Preview.controls[id] else {
            return Preview.failure("No enabled text field for node \(id).")
        }
        guard (0...65_536).contains(length) else {
            return Preview.failure("Text field input must fit in 64 KiB of UTF-8.")
        }

        do {
            guard let bytes = try readInput(length: Int(length)) else {
                return Preview.failure("Incomplete text field input.")
            }
            guard let value = String(bytes: bytes, encoding: .utf8) else {
                return Preview.failure("Invalid UTF-8 text field input.")
            }
            action(value)
            return Preview.publish()
        } catch {
            return Preview.failure("Could not read text field input: \(error)")
        }
    }
}

@c(pilotclaw_app_focus_input)
public func focusInputApp(_ id: UInt32) -> Int32 {
    MainActor.assumeIsolated {
        if Preview.focusedInput?.id == id { return 0 }
        if let previous = Preview.focusedInput {
            // The field can disappear from the new tree before the browser reports its blur.
            if case .focus(let update) = Preview.controls[previous.id] {
                update(false)
            } else {
                previous.update(false)
            }
        }
        Preview.focusedInput = nil
        if case .focus(let update) = Preview.controls[id] {
            update(true)
            Preview.focusedInput = (id, update)
        }
        return Preview.publish(onlyIfChanged: true)
    }
}

func readInput(length: Int) throws -> Data? {
    var bytes = Data()
    while bytes.count < length {
        guard let chunk = try FileHandle.standardInput.read(upToCount: min(65_536, length - bytes.count)),
              !chunk.isEmpty else { return nil }
        bytes.append(chunk)
    }
    return bytes
}
#endif
