#if os(WASI)
import Synchronization

/// A name interned as a pointer-sized identity for use as an association key.
@frozen
public struct Selector: Hashable, Sendable {
    private static let addresses = Mutex<[[UInt8]: UInt]>([:])
    private let address: UInt

    public init(_ name: String) {
        let bytes = Array(name.utf8)
        address = Self.addresses.withLock { addresses in
            if let address = addresses[bytes] { return address }
            // Keep each token allocated for the life of the guest so its address is never reused.
            let token = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1)
            let address = UInt(bitPattern: token)
            addresses[bytes] = address
            return address
        }
    }
}

public enum objc_AssociationPolicy: UInt, Sendable {
    case OBJC_ASSOCIATION_ASSIGN = 0
    case OBJC_ASSOCIATION_RETAIN_NONATOMIC = 1
    case OBJC_ASSOCIATION_RETAIN = 769
}

@MainActor
package protocol ObjectAssociationOwner: AnyObject {
    var objectAssociations: ObjectAssociations { get set }
}

/// Stored on the owner so releasing it also releases its retained values.
package struct ObjectAssociations {
    fileprivate var values: [UnsafeRawPointer: Association] = [:]

    package init() {}
}

fileprivate enum Association {
    case retained(Any)
    case assigned(WeakReference)

    var value: Any? {
        switch self {
        case .retained(let value): value
        case .assigned(let reference): reference.object
        }
    }
}

fileprivate final class WeakReference {
    weak var object: AnyObject?

    init(_ object: AnyObject) {
        self.object = object
    }
}

@MainActor
private func associationOwner(_ object: AnyObject) -> any ObjectAssociationOwner {
    guard let owner = object as? any ObjectAssociationOwner else {
        preconditionFailure("Object associations in UIKit previews require a UIResponder owner.")
    }
    return owner
}

@MainActor
public func objc_getAssociatedObject(_ object: AnyObject, _ key: UnsafeRawPointer) -> Any? {
    associationOwner(object).objectAssociations.values[key]?.value
}

@MainActor
public func objc_setAssociatedObject(
    _ object: AnyObject, _ key: UnsafeRawPointer, _ value: Any?, _ policy: objc_AssociationPolicy
) {
    let owner = associationOwner(object)
    let previous: Association?
    if let value {
        let association: Association
        switch policy {
        case .OBJC_ASSOCIATION_ASSIGN:
            precondition(type(of: value) is AnyClass, "OBJC_ASSOCIATION_ASSIGN requires a reference value.")
            association = .assigned(WeakReference(value as AnyObject))
        case .OBJC_ASSOCIATION_RETAIN, .OBJC_ASSOCIATION_RETAIN_NONATOMIC:
            association = .retained(value)
        }
        previous = owner.objectAssociations.values.updateValue(association, forKey: key)
    } else {
        previous = owner.objectAssociations.values.removeValue(forKey: key)
    }
    // A value's deinit may reenter the API. Release it after mutating the dictionary.
    withExtendedLifetime(previous) {}
}
#endif
