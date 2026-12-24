#if os(WASI)
import Foundation
import PilotClawRuntime
import SwiftOpenUI

public protocol Gesture {
    associatedtype Value
}

public struct GestureMask: OptionSet, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let none: Self = []
    public static let gesture = Self(rawValue: 1)
    public static let subviews = Self(rawValue: 2)
    public static let all: Self = [.gesture, .subviews]
}

public enum CoordinateSpace: Equatable {
    case local, global, named(AnyHashable)

    fileprivate func validate() throws {
        if case .named = self { throw PreviewFailure("Gesture coordinate spaces support local and global coordinates.") }
    }

    fileprivate func location(in event: GestureEvent, start: Bool = false) -> CGPoint {
        if self == .global {
            return start ? CGPoint(x: event.startX, y: event.startY) : CGPoint(x: event.x, y: event.y)
        }
        return start ? event.startLocation : event.location
    }
}

struct GestureHandler<Value> {
    let spec: GestureSpec
    let value: (GestureEvent) -> Value
    var handle: (GestureEvent) -> Void = { _ in }
}

@MainActor
protocol PreviewRecognizer<Value>: Gesture {
    func previewHandler() throws -> GestureHandler<Value>
}

public struct GestureCallbacks<Base: Gesture>: Gesture {
    public typealias Value = Base.Value
    fileprivate let base: Base
    fileprivate var changed: ((Value) -> Void)?
    fileprivate var ended: ((Value) -> Void)?

    public func onChanged(_ action: @escaping (Value) -> Void) -> Self {
        var result = self
        let previous = changed
        result.changed = { value in
            previous?(value)
            action(value)
        }
        return result
    }

    public func onEnded(_ action: @escaping (Value) -> Void) -> Self {
        var result = self
        let previous = ended
        result.ended = { value in
            previous?(value)
            action(value)
        }
        return result
    }
}

extension GestureCallbacks: PreviewRecognizer {
    func previewHandler() throws -> GestureHandler<Value> {
        guard let recognizer = base as? any PreviewRecognizer<Value> else {
            throw PreviewFailure("Unsupported SwiftUI gesture: \(Base.self).")
        }
        let child = try recognizer.previewHandler()
        return GestureHandler(spec: child.spec, value: child.value) { event in
            child.handle(event)
            switch event.phase {
            case .changed: changed?(child.value(event))
            case .recognized:
                let value = child.value(event)
                changed?(value)
                ended?(value)
            case .ended: ended?(child.value(event))
            case .began, .released, .cancelled: break
            }
        }
    }
}

extension Gesture {
    public func onChanged(_ action: @escaping (Value) -> Void) -> GestureCallbacks<Self> {
        GestureCallbacks(base: self, changed: action)
    }

    public func onEnded(_ action: @escaping (Value) -> Void) -> GestureCallbacks<Self> {
        GestureCallbacks(base: self, ended: action)
    }
}

@propertyWrapper
public struct GestureState<Value>: AnyStateStorageProvider {
    private let storage: State<Value>
    private let initialValue: Value
    private let resetTransaction: Transaction

    public init(wrappedValue: Value, resetTransaction: Transaction = Transaction()) {
        storage = State(wrappedValue: wrappedValue)
        initialValue = wrappedValue
        self.resetTransaction = resetTransaction
    }

    public init(initialValue: Value, resetTransaction: Transaction = Transaction()) {
        self.init(wrappedValue: initialValue, resetTransaction: resetTransaction)
    }

    public var wrappedValue: Value { storage.wrappedValue }
    public var projectedValue: Self { self }
    public var anyStorage: AnyStateStorage { storage.anyStorage }

    fileprivate func setValue(_ value: Value, transaction: Transaction) {
        if let animation = transaction.animation, !transaction.disablesAnimations {
            withAnimation(animation) { storage.wrappedValue = value }
        } else {
            storage.wrappedValue = value
        }
    }

    fileprivate func reset() { setValue(initialValue, transaction: resetTransaction) }
}

public struct GestureStateGesture<Base: Gesture, State>: Gesture {
    public typealias Value = Base.Value
    fileprivate let base: Base
    fileprivate let state: GestureState<State>
    fileprivate let update: (Value, inout State, inout Transaction) -> Void
}

extension GestureStateGesture: PreviewRecognizer {
    func previewHandler() throws -> GestureHandler<Value> {
        guard let recognizer = base as? any PreviewRecognizer<Value> else {
            throw PreviewFailure("Unsupported SwiftUI gesture: \(Base.self).")
        }
        let child = try recognizer.previewHandler()
        let spec: GestureSpec
        if case .longPress(let duration, let distance, _, let movement, let dropGroup) = child.spec {
            spec = .longPress(minimumDuration: duration, maximumDistance: distance, reportsPressing: true,
                              reportsMovement: movement, dropGroup: dropGroup)
        } else {
            spec = child.spec
        }
        return GestureHandler(spec: spec, value: child.value) { event in
            child.handle(event)
            switch event.phase {
            case .changed, .recognized:
                var value = state.wrappedValue
                var transaction = Transaction()
                update(child.value(event), &value, &transaction)
                state.setValue(value, transaction: transaction)
            case .ended, .released, .cancelled:
                state.reset()
            case .began:
                break
            }
        }
    }
}

extension Gesture {
    public func updating<State>(_ state: GestureState<State>,
                                body: @escaping (Value, inout State, inout Transaction) -> Void)
        -> GestureStateGesture<Self, State> {
        GestureStateGesture(base: self, state: state, update: body)
    }
}

public struct DragGesture: Gesture {
    public struct Value {
        public let time: Date
        public let startLocation: CGPoint
        public let location: CGPoint
        public let velocity: CGSize
        public var translation: CGSize {
            CGSize(width: location.x - startLocation.x, height: location.y - startLocation.y)
        }
        public var predictedEndLocation: CGPoint {
            CGPoint(x: location.x + velocity.width / 4, y: location.y + velocity.height / 4)
        }
        public var predictedEndTranslation: CGSize {
            CGSize(width: predictedEndLocation.x - startLocation.x, height: predictedEndLocation.y - startLocation.y)
        }
    }

    public var minimumDistance: CGFloat
    public var coordinateSpace: CoordinateSpace

    public init(minimumDistance: CGFloat = 10, coordinateSpace: CoordinateSpace = .local) {
        self.minimumDistance = minimumDistance
        self.coordinateSpace = coordinateSpace
    }
}

extension DragGesture: PreviewRecognizer {
    func previewHandler() throws -> GestureHandler<Value> {
        try coordinateSpace.validate()
        return GestureHandler(spec: .drag(minimumDistance: minimumDistance)) { event in
            Value(time: Date(timeIntervalSince1970: event.time), startLocation: coordinateSpace.location(in: event, start: true),
                  location: coordinateSpace.location(in: event),
                  velocity: CGSize(width: event.velocityX, height: event.velocityY))
        }
    }
}

public struct TapGesture: Gesture {
    public typealias Value = Void
    public var count: Int
    public init(count: Int = 1) { self.count = count }
}

extension TapGesture: PreviewRecognizer {
    func previewHandler() -> GestureHandler<Value> {
        GestureHandler(spec: .tap(count: count), value: { _ in () })
    }
}

public struct SpatialTapGesture: Gesture {
    public struct Value { public let location: CGPoint }
    public var count: Int
    public var coordinateSpace: CoordinateSpace

    public init(count: Int = 1, coordinateSpace: CoordinateSpace = .local) {
        self.count = count
        self.coordinateSpace = coordinateSpace
    }
}

extension SpatialTapGesture: PreviewRecognizer {
    func previewHandler() throws -> GestureHandler<Value> {
        try coordinateSpace.validate()
        return GestureHandler(spec: .tap(count: count)) { Value(location: coordinateSpace.location(in: $0)) }
    }
}

public struct LongPressGesture: Gesture {
    public typealias Value = Bool
    public var minimumDuration: Double
    public var maximumDistance: CGFloat
    fileprivate var pressing: ((Bool) -> Void)?

    public init(minimumDuration: Double = 0.5, maximumDistance: CGFloat = 10) {
        self.minimumDuration = minimumDuration
        self.maximumDistance = maximumDistance
    }
}

extension LongPressGesture: PreviewRecognizer {
    func previewHandler() -> GestureHandler<Value> {
        GestureHandler(spec: .longPress(minimumDuration: minimumDuration, maximumDistance: maximumDistance,
                                        reportsPressing: pressing != nil), value: { _ in true }) { event in
            switch event.phase {
            case .began: pressing?(true)
            case .cancelled, .released, .ended: pressing?(false)
            case .changed, .recognized: break
            }
        }
    }
}

public struct MagnifyGesture: Gesture {
    public struct Value {
        public let time: Date
        public let magnification: CGFloat
        public let velocity: CGFloat
        public let startAnchor: UnitPoint
        public let startLocation: CGPoint
    }
    public var minimumScaleDelta: CGFloat
    public init(minimumScaleDelta: CGFloat = 0.01) { self.minimumScaleDelta = minimumScaleDelta }
}

extension MagnifyGesture: PreviewRecognizer {
    func previewHandler() -> GestureHandler<Value> {
        GestureHandler(spec: .magnify(minimumScaleDelta: minimumScaleDelta)) { event in
            Value(time: Date(timeIntervalSince1970: event.time), magnification: event.scale, velocity: event.scalarVelocity,
                  startAnchor: event.startAnchor, startLocation: event.startLocation)
        }
    }
}

public struct RotateGesture: Gesture {
    public struct Value {
        public let time: Date
        public let rotation: Angle
        public let velocity: Angle
        public let startAnchor: UnitPoint
        public let startLocation: CGPoint
    }
    public var minimumAngleDelta: Angle
    public init(minimumAngleDelta: Angle = .degrees(1)) { self.minimumAngleDelta = minimumAngleDelta }
}

extension RotateGesture: PreviewRecognizer {
    func previewHandler() -> GestureHandler<Value> {
        GestureHandler(spec: .rotate(minimumAngleDelta: minimumAngleDelta.degrees)) { event in
            Value(time: Date(timeIntervalSince1970: event.time), rotation: .degrees(event.rotation),
                  velocity: .degrees(event.scalarVelocity), startAnchor: event.startAnchor, startLocation: event.startLocation)
        }
    }
}

public struct MagnificationGesture: Gesture {
    public typealias Value = CGFloat
    public var minimumScaleDelta: CGFloat
    public init(minimumScaleDelta: CGFloat = 0.01) { self.minimumScaleDelta = minimumScaleDelta }
}

extension MagnificationGesture: PreviewRecognizer {
    func previewHandler() -> GestureHandler<Value> {
        GestureHandler(spec: .magnify(minimumScaleDelta: minimumScaleDelta), value: { event in CGFloat(event.scale) })
    }
}

public struct RotationGesture: Gesture {
    public typealias Value = Angle
    public var minimumAngleDelta: Angle
    public init(minimumAngleDelta: Angle = .degrees(1)) { self.minimumAngleDelta = minimumAngleDelta }
}

extension RotationGesture: PreviewRecognizer {
    func previewHandler() -> GestureHandler<Value> {
        GestureHandler(spec: .rotate(minimumAngleDelta: minimumAngleDelta.degrees), value: { .degrees($0.rotation) })
    }
}

private extension GestureEvent {
    var startAnchor: UnitPoint { UnitPoint(x: startLocation.x / width, y: startLocation.y / height) }
}

@MainActor
protocol PreviewGestureModifier {
    var gestureContent: any View { get }
    var mask: GestureMask { get }
    var priority: GesturePriority { get }
    func previewRegistration() throws -> (GestureSpec, (GestureEvent) -> Void)
}

private struct GestureView<Content: View, Recognizer: Gesture>: View, PreviewGestureModifier {
    let content: Content
    let recognizer: Recognizer
    let mask: GestureMask
    let priority: GesturePriority
    var gestureContent: any View { content }
    var body: Never { fatalError("GestureView is a primitive view.") }

    func previewRegistration() throws -> (GestureSpec, (GestureEvent) -> Void) {
        guard let recognizer = recognizer as? any PreviewRecognizer<Recognizer.Value> else {
            throw PreviewFailure("Unsupported SwiftUI gesture: \(Recognizer.self).")
        }
        let handler = try recognizer.previewHandler()
        return (handler.spec, handler.handle)
    }
}

extension TapGestureView: PreviewGestureModifier {
    var gestureContent: any View { content }
    var mask: GestureMask { .all }
    var priority: GesturePriority { .normal }
    func previewRegistration() -> (GestureSpec, (GestureEvent) -> Void) {
        (.tap(count: count), { if $0.phase == .ended { action() } })
    }
}

extension LongPressGestureView: PreviewGestureModifier {
    var gestureContent: any View { content }
    var mask: GestureMask { .all }
    var priority: GesturePriority { .normal }
    func previewRegistration() -> (GestureSpec, (GestureEvent) -> Void) {
        (.longPress(minimumDuration: minimumDuration, maximumDistance: 10, reportsPressing: false),
         { if $0.phase == .recognized { action() } })
    }
}

@MainActor
protocol PreviewHitTesting {
    var hitTestingContent: any View { get }
    var hitTestingAllowed: Bool { get }
}

private struct HitTestingView<Content: View>: View, PreviewHitTesting {
    let content: Content
    let hitTestingAllowed: Bool
    var hitTestingContent: any View { content }
    var body: Never { fatalError("HitTestingView is a primitive view.") }
}

extension View {
    public func gesture<G: Gesture>(_ gesture: G, including mask: GestureMask = .all) -> some View {
        GestureView(content: self, recognizer: gesture, mask: mask, priority: .normal)
    }

    public func highPriorityGesture<G: Gesture>(_ gesture: G, including mask: GestureMask = .all) -> some View {
        GestureView(content: self, recognizer: gesture, mask: mask, priority: .high)
    }

    public func simultaneousGesture<G: Gesture>(_ gesture: G, including mask: GestureMask = .all) -> some View {
        GestureView(content: self, recognizer: gesture, mask: mask, priority: .simultaneous)
    }

    public func onTapGesture(count: Int = 1, coordinateSpace: CoordinateSpace = .local,
                             perform action: @escaping (CGPoint) -> Void) -> some View {
        gesture(SpatialTapGesture(count: count, coordinateSpace: coordinateSpace).onEnded { action($0.location) })
    }

    public func onLongPressGesture(minimumDuration: Double = 0.5, maximumDistance: CGFloat = 10,
                                   perform action: @escaping () -> Void,
                                   onPressingChanged: ((Bool) -> Void)? = nil) -> some View {
        var press = LongPressGesture(minimumDuration: minimumDuration, maximumDistance: maximumDistance)
        press.pressing = onPressingChanged
        return gesture(press.onEnded { _ in action() })
    }

    public func allowsHitTesting(_ enabled: Bool) -> some View {
        HitTestingView(content: self, hitTestingAllowed: enabled)
    }
}
#endif
