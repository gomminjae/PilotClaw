import ObjectiveC
import SwiftUI
import UIKit

@main
struct AssociationApp: App {
    init() {
        MainActor.assumeIsolated { AssociationChecks.run() }
    }

    var body: some Scene {
        WindowGroup { AssociationScreen() }
    }
}

private struct AssociationScreen: View {
    @State private var runs = 0

    var body: some View {
        VStack(spacing: 12) {
            Text("Association checks passed")
            Text("Rechecks: \(runs)")
            Button("Check associations again") {
                MainActor.assumeIsolated { AssociationChecks.run() }
                runs += 1
            }
        }
        .padding()
    }
}

private extension UIView {
    var associatedController: UIViewController? {
        get {
            let key = unsafeBitCast(Selector(#function), to: UnsafeRawPointer.self)
            return objc_getAssociatedObject(self, key) as? UIViewController
        }
        set {
            let key = unsafeBitCast(Selector(#function), to: UnsafeRawPointer.self)
            objc_setAssociatedObject(self, key, newValue, .OBJC_ASSOCIATION_ASSIGN)
        }
    }

    var isTagged: Bool {
        get {
            let key = unsafeBitCast(Selector(#function), to: UnsafeRawPointer.self)
            return objc_getAssociatedObject(self, key) as? Bool ?? false
        }
        set {
            let key = unsafeBitCast(Selector(#function), to: UnsafeRawPointer.self)
            objc_setAssociatedObject(self, key, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }
}

@MainActor
private enum AssociationChecks {
    private final class Payload {}

    static func run() {
        checkIdentity()
        checkRetain(.OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        checkRetain(.OBJC_ASSOCIATION_RETAIN)
        checkAssign()
        checkOwnerLifetime()
        print("Association checks passed")
    }

    private static func checkIdentity() {
        let first = UIScrollView()
        let second = UIScrollView()
        let controller = UIViewController()
        let replacement = UIViewController()
        precondition(!first.isTagged && first.associatedController == nil, "fresh view started with associations")
        first.isTagged = true
        first.associatedController = controller
        precondition(first.isTagged && first.associatedController === controller, "same-key access lost a value")
        precondition(!second.isTagged && second.associatedController == nil, "associations crossed view identities")
        first.associatedController = replacement
        precondition(first.associatedController === replacement, "assign reassignment lost reference identity")
        first.associatedController = nil
        precondition(first.associatedController == nil && first.isTagged, "nil removed the wrong association")

        let name = ["association", "Key"].joined()
        let key = unsafeBitCast(Selector(name), to: UnsafeRawPointer.self)
        let same = unsafeBitCast(Selector(("associationKey")), to: UnsafeRawPointer.self)
        let other = unsafeBitCast(Selector(("otherAssociationKey")), to: UnsafeRawPointer.self)
        precondition(key == same && key != other, "selector addresses did not track name identity")
    }

    private static func checkRetain(_ policy: objc_AssociationPolicy) {
        let owner = UIView()
        var key: UInt8 = 0
        withUnsafePointer(to: &key) { pointer in
            var original: Payload? = Payload()
            weak let weakOriginal = original
            objc_setAssociatedObject(owner, pointer, original, policy)
            original = nil
            precondition(weakOriginal != nil, "retain did not keep its value alive")

            var replacement: Payload? = Payload()
            weak let weakReplacement = replacement
            objc_setAssociatedObject(owner, pointer, replacement, policy)
            replacement = nil
            precondition(weakOriginal == nil && weakReplacement != nil, "reassignment did not replace ownership")

            objc_setAssociatedObject(owner, pointer, nil, policy)
            precondition(weakReplacement == nil, "nil did not release the retained value")
            precondition(objc_getAssociatedObject(owner, pointer) == nil, "removed key still returned a value")
        }
    }

    private static func checkAssign() {
        let owner = UIView()
        var value: Payload? = Payload()
        weak let weakValue = value
        let key = unsafeBitCast(Selector(#function), to: UnsafeRawPointer.self)
        objc_setAssociatedObject(owner, key, value, .OBJC_ASSOCIATION_ASSIGN)
        value = nil
        precondition(weakValue == nil, "assign kept its value alive")
        // Native assign can dangle after the value dies. Remove the entry before reading it.
        objc_setAssociatedObject(owner, key, nil, .OBJC_ASSOCIATION_ASSIGN)
        precondition(objc_getAssociatedObject(owner, key) == nil, "assign entry remained after removal")
    }

    private static func checkOwnerLifetime() {
        let key = unsafeBitCast(Selector(#function), to: UnsafeRawPointer.self)
        var owner: UIViewController? = UIViewController()
        var value: Payload? = Payload()
        weak let weakOwner = owner
        weak let weakValue = value
        objc_setAssociatedObject(owner!, key, value, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        value = nil
        precondition(weakValue != nil, "controller did not retain the associated value")
        owner = nil
        precondition(weakOwner == nil && weakValue == nil, "associations outlived their owner")

        for _ in 0..<64 {
            let freshOwner = UIViewController()
            precondition(objc_getAssociatedObject(freshOwner, key) == nil, "new owner saw stale data")
        }
    }
}
