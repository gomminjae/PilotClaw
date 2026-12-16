#if os(WASI)
import Foundation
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

public struct DragGesture: Gesture {
    public struct Value {
        public let startLocation: CGPoint
        public let location: CGPoint
        public var translation: CGSize {
            CGSize(width: location.x - startLocation.x, height: location.y - startLocation.y)
        }
    }

    let minimumDistance: CGFloat
    var changed: ((Value) -> Void)?
    var ended: ((Value) -> Void)?

    public init(minimumDistance: CGFloat = 10) { self.minimumDistance = minimumDistance }

    public func onChanged(_ action: @escaping (Value) -> Void) -> Self {
        var gesture = self
        gesture.changed = action
        return gesture
    }

    public func onEnded(_ action: @escaping (Value) -> Void) -> Self {
        var gesture = self
        gesture.ended = action
        return gesture
    }
}

protocol PreviewGestureModifier {
    var gestureContent: any View { get }
    var mask: GestureMask { get }
    var dragGesture: DragGesture? { get }
}

private struct GestureView<Content: View, Recognizer: Gesture>: View, PreviewGestureModifier {
    let content: Content
    let recognizer: Recognizer
    let mask: GestureMask
    var gestureContent: any View { content }
    var dragGesture: DragGesture? { recognizer as? DragGesture }
    var body: Never { fatalError("GestureView is a primitive view.") }
}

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
        GestureView(content: self, recognizer: gesture, mask: mask)
    }

    public func allowsHitTesting(_ enabled: Bool) -> some View {
        HitTestingView(content: self, hitTestingAllowed: enabled)
    }
}
#endif
