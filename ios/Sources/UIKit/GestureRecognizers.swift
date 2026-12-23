#if os(WASI)
import Foundation
import PilotClawRuntime

@MainActor
open class UIGestureRecognizer {
    public enum State {
        case possible, began, changed, ended, cancelled, failed
        public static var recognized: Self { .ended }
    }

    public private(set) var state: State = .possible
    open var isEnabled = true
    open var cancelsTouchesInView = true
    public internal(set) weak var view: UIView?
    var previewID: UInt32?
    private var actions: [UIAction] = []
    private var event: GestureEvent?

    public init() {}

    public convenience init(action: UIAction) {
        self.init()
        addAction(action)
    }

    // Objective-C selectors are unavailable on the browser target.
    open func addAction(_ action: UIAction) {
        if !actions.contains(where: { $0 === action }) { actions.append(action) }
    }

    open func removeAction(_ action: UIAction) { actions.removeAll { $0 === action } }

    open func location(in view: UIView?) -> CGPoint {
        guard let event else { return .zero }
        guard let view else { return CGPoint(x: event.x, y: event.y) }
        let source = self.view?.previewWindowOrigin ?? .zero
        let target = view.previewWindowOrigin
        return CGPoint(x: event.location.x + source.x - target.x + view.bounds.minX,
                       y: event.location.y + source.y - target.y + view.bounds.minY)
    }

    func previewSpec() throws -> GestureSpec? { nil }
    func store(_ event: GestureEvent) {}

    func receive(_ event: GestureEvent) {
        guard isEnabled, view != nil else { return }
        switch event.phase {
        case .began:
            return
        case .recognized:
            state = .began
        case .changed:
            state = state == .began || state == .changed ? .changed : .began
        case .ended, .released:
            guard event.phase != .released || state == .began || state == .changed else { return }
            state = .ended
        case .cancelled:
            guard state == .began || state == .changed else { return }
            state = .cancelled
        }
        self.event = event
        store(event)
        for action in actions { action.perform(sender: self) }
    }
}

open class UITapGestureRecognizer: UIGestureRecognizer {
    open var numberOfTapsRequired = 1
    open var numberOfTouchesRequired = 1

    override func previewSpec() throws -> GestureSpec? {
        guard numberOfTouchesRequired == 1 else {
            throw PreviewFailure("UITapGestureRecognizer requires one touch in the browser preview.")
        }
        return .tap(count: numberOfTapsRequired)
    }
}

open class UILongPressGestureRecognizer: UIGestureRecognizer {
    open var numberOfTapsRequired = 0
    open var numberOfTouchesRequired = 1
    open var minimumPressDuration: TimeInterval = 0.5
    open var allowableMovement: CGFloat = 10

    override func previewSpec() throws -> GestureSpec? {
        guard numberOfTapsRequired == 0, numberOfTouchesRequired == 1 else {
            throw PreviewFailure("UILongPressGestureRecognizer requires one touch and zero preceding taps.")
        }
        return .longPress(minimumDuration: minimumPressDuration, maximumDistance: allowableMovement,
                          reportsPressing: true, reportsMovement: true)
    }
}

open class UIPanGestureRecognizer: UIGestureRecognizer {
    open var minimumNumberOfTouches = 1
    open var maximumNumberOfTouches = Int.max
    private var delta = CGPoint.zero
    private var offset = CGPoint.zero
    private var speed = CGPoint.zero

    open func translation(in view: UIView?) -> CGPoint {
        CGPoint(x: delta.x + offset.x, y: delta.y + offset.y)
    }

    open func setTranslation(_ translation: CGPoint, in view: UIView?) {
        offset = CGPoint(x: translation.x - delta.x, y: translation.y - delta.y)
    }

    open func velocity(in view: UIView?) -> CGPoint { speed }

    override func store(_ event: GestureEvent) {
        if state == .began { offset = .zero }
        delta = CGPoint(x: event.x - event.startX, y: event.y - event.startY)
        speed = CGPoint(x: event.velocityX, y: event.velocityY)
    }

    override func previewSpec() throws -> GestureSpec? {
        guard minimumNumberOfTouches == 1, maximumNumberOfTouches >= 1 else {
            throw PreviewFailure("UIPanGestureRecognizer requires one touch in the browser preview.")
        }
        return .drag(minimumDistance: 10)
    }
}

open class UIPinchGestureRecognizer: UIGestureRecognizer {
    private var relativeScale = 1.0
    private var scaleFactor = 1.0
    public private(set) var velocity: CGFloat = 0
    open var scale: CGFloat {
        get { relativeScale * scaleFactor }
        set {
            if newValue.isFinite, relativeScale > 0 { scaleFactor = newValue / relativeScale }
        }
    }

    override func store(_ event: GestureEvent) {
        if state == .began { scaleFactor = 1 }
        relativeScale = event.scale
        velocity = event.scalarVelocity * scaleFactor
    }

    override func previewSpec() -> GestureSpec? { .magnify(minimumScaleDelta: 0.01) }
}

open class UIRotationGestureRecognizer: UIGestureRecognizer {
    private var angle = 0.0
    private var offset = 0.0
    public private(set) var velocity: CGFloat = 0
    open var rotation: CGFloat {
        get { angle + offset }
        set { if newValue.isFinite { offset = newValue - angle } }
    }

    override func store(_ event: GestureEvent) {
        if state == .began { offset = 0 }
        angle = event.rotation * .pi / 180
        velocity = event.scalarVelocity * .pi / 180
    }

    override func previewSpec() -> GestureSpec? { .rotate(minimumAngleDelta: 1) }
}

open class UISwipeGestureRecognizer: UIGestureRecognizer {
    public struct Direction: OptionSet, Sendable {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let right = Direction(rawValue: 1)
        public static let left = Direction(rawValue: 2)
        public static let up = Direction(rawValue: 4)
        public static let down = Direction(rawValue: 8)
    }

    open var direction: Direction = .right
    open var numberOfTouchesRequired = 1

    override func previewSpec() throws -> GestureSpec? {
        guard numberOfTouchesRequired == 1, direction.rawValue > 0, direction.rawValue <= 15 else {
            throw PreviewFailure("UISwipeGestureRecognizer requires one touch and at least one supported direction.")
        }
        return .swipe(directions: UInt8(direction.rawValue))
    }
}

extension UIView {
    var previewWindowOrigin: CGPoint {
        guard let superview else { return .zero }
        let parent = superview.previewWindowOrigin
        return CGPoint(x: parent.x + frame.minX - superview.bounds.minX,
                       y: parent.y + frame.minY - superview.bounds.minY)
    }
}
#endif
