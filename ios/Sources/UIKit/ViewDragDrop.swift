#if os(WASI)
import Foundation
import PilotClawRuntime

@MainActor
public protocol UIInteraction: NSObjectProtocol {
    var view: UIView? { get }
    func willMove(to view: UIView?)
    func didMove(to view: UIView?)
}

public enum UIDropOperation: UInt, Sendable { case cancel, forbidden, copy, move }
public enum UIDropSessionProgressIndicatorStyle: UInt, Sendable { case none, `default` }

@MainActor
open class UIDragItem: NSObject {
    public let itemProvider: NSItemProvider
    open var localObject: Any?

    public init(itemProvider: NSItemProvider) {
        self.itemProvider = itemProvider
        super.init()
    }
}

@MainActor
open class UIDropProposal: NSObject {
    public let operation: UIDropOperation
    open var isPrecise = false
    open var prefersFullSizePreview = false

    public init(operation: UIDropOperation) {
        self.operation = operation
        super.init()
    }
}

@MainActor
public protocol UIDragDropSession: NSObjectProtocol {
    var items: [UIDragItem] { get }
    var allowsMoveOperation: Bool { get }
    var isRestrictedToDraggingApplication: Bool { get }
    func location(in view: UIView?) -> CGPoint
    func hasItemsConforming(toTypeIdentifiers typeIdentifiers: [String]) -> Bool
    func canLoadObjects(ofClass aClass: any NSItemProviderReading.Type) -> Bool
}

@MainActor
public protocol UIDragSession: UIDragDropSession {
    var localContext: Any? { get set }
}

@MainActor
public protocol UIDropSession: UIDragDropSession {
    var localDragSession: (any UIDragSession)? { get }
    var progressIndicatorStyle: UIDropSessionProgressIndicatorStyle { get set }
    @discardableResult
    func loadObjects<T: NSItemProviderReading>(ofClass: T.Type, completion: @escaping @MainActor ([T]) -> Void) -> Progress
}

@MainActor
public protocol UIDragInteractionDelegate: AnyObject {
    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: any UIDragSession) -> [UIDragItem]
    func dragInteraction(_ interaction: UIDragInteraction, sessionAllowsMoveOperation session: any UIDragSession) -> Bool
    func dragInteraction(_ interaction: UIDragInteraction, sessionWillBegin session: any UIDragSession)
    func dragInteraction(_ interaction: UIDragInteraction, sessionDidMove session: any UIDragSession)
    func dragInteraction(_ interaction: UIDragInteraction, session: any UIDragSession, didEndWith operation: UIDropOperation)
}

extension UIDragInteractionDelegate {
    public func dragInteraction(_ interaction: UIDragInteraction, sessionAllowsMoveOperation session: any UIDragSession) -> Bool { true }
    public func dragInteraction(_ interaction: UIDragInteraction, sessionWillBegin session: any UIDragSession) {}
    public func dragInteraction(_ interaction: UIDragInteraction, sessionDidMove session: any UIDragSession) {}
    public func dragInteraction(_ interaction: UIDragInteraction, session: any UIDragSession, didEndWith operation: UIDropOperation) {}
}

@MainActor
public protocol UIDropInteractionDelegate: AnyObject {
    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: any UIDropSession)
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession) -> UIDropProposal
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: any UIDropSession)
    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession)
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: any UIDropSession)
}

extension UIDropInteractionDelegate {
    public func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool { true }
    public func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: any UIDropSession) {}
    public func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession) -> UIDropProposal {
        UIDropProposal(operation: .cancel)
    }
    public func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: any UIDropSession) {}
    public func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {}
    public func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: any UIDropSession) {}
}

@MainActor
open class UIDropInteraction: NSObject, UIInteraction {
    public private(set) weak var view: UIView?
    public private(set) weak var delegate: (any UIDropInteractionDelegate)?
    open var allowsSimultaneousDropSessions = false

    public init(delegate: any UIDropInteractionDelegate) {
        self.delegate = delegate
        super.init()
    }

    open func willMove(to view: UIView?) {}
    open func didMove(to view: UIView?) { self.view = view }
}

@MainActor
open class UIDragInteraction: NSObject, UIInteraction {
    public private(set) weak var view: UIView?
    public private(set) weak var delegate: (any UIDragInteractionDelegate)?
    public static var isEnabledByDefault: Bool { true }
    open var isEnabled = true { didSet { if !isEnabled { end(.cancel) } } }
    open var allowsSimultaneousRecognitionDuringLift = false
    let previewDragID = Preview.allocateViewID()
    private var session: ViewDragSession?
    private static weak var active: UIDragInteraction?

    public init(delegate: any UIDragInteractionDelegate) {
        self.delegate = delegate
        super.init()
    }

    open func willMove(to view: UIView?) { if view !== self.view { end(.cancel) } }
    open func didMove(to view: UIView?) { self.view = view }

    static func validateSource(in root: UIView, controls: [UInt32: Control]) -> Bool {
        guard let drag = active, drag.session?.root === root, controls[drag.previewDragID] == nil else { return false }
        drag.end(.cancel)
        return true
    }

    func receive(_ event: GestureEvent, in root: UIView, excluding excluded: Set<ObjectIdentifier>) {
        if event.phase == .cancelled {
            end(.cancel)
            return
        }
        guard isEnabled, let view, view === root || view.isDescendant(of: root) else { return }
        if event.phase == .recognized {
            guard Self.active == nil, let delegate else { return }
            let session = ViewDragSession(root: root, origin: view.previewWindowOrigin, event: event)
            let items = delegate.dragInteraction(self, itemsForBeginning: session)
            guard !items.isEmpty, self.view === view, isEnabled, Self.active == nil else { return }
            session.items = items
            session.allowsMoveOperation = delegate.dragInteraction(self, sessionAllowsMoveOperation: session)
            guard self.view === view, isEnabled, Self.active == nil else { return }
            self.session = session
            Self.active = self
            delegate.dragInteraction(self, sessionWillBegin: session)
        }
        guard let session, session.root === root else { return }
        session.update(event)
        delegate?.dragInteraction(self, sessionDidMove: session)
        guard self.session === session else { return }
        updateDestination(session, in: root, excluding: excluded)
        guard self.session === session, event.phase == .released || event.phase == .ended else { return }
        guard let target = session.target, let destination = target.view, !destination.isHidden,
              destination === root || destination.isDescendant(of: root),
              let receiver = target.delegate, session.operation == .copy || session.operation == .move else {
            end(.cancel)
            return
        }
        // Clear the live gesture before calling app code. A successful drop may remove its own views.
        self.session = nil
        Self.active = nil
        session.canLoad = true
        receiver.dropInteraction(target, performDrop: session)
        session.canLoad = false
        complete(session, operation: session.operation)
    }

    private func updateDestination(_ session: ViewDragSession, in root: UIView, excluding excluded: Set<ObjectIdentifier>) {
        let hit = root.dropHit(at: session.point, excluding: excluded)
        var view = hit
        var candidate: UIDropInteraction?
        while let current = view {
            for interaction in current.interactions.compactMap({ $0 as? UIDropInteraction }) {
                if interaction === session.target || interaction.delegate?.dropInteraction(interaction, canHandle: session) == true {
                    candidate = interaction
                    break
                }
            }
            if candidate != nil || current === root { break }
            view = current.superview
        }
        guard self.session === session else { return }
        if candidate !== session.target {
            let previous = session.target
            session.target = nil
            session.operation = .cancel
            if let previous { previous.delegate?.dropInteraction(previous, sessionDidExit: session) }
            guard self.session === session else { return }
            if let candidate, let view = candidate.view, !view.isHidden, view === root || view.isDescendant(of: root) {
                session.target = candidate
                if !session.visited.contains(where: { $0 === candidate }) { session.visited.append(candidate) }
                candidate.delegate?.dropInteraction(candidate, sessionDidEnter: session)
            }
        }
        guard self.session === session, let target = session.target else { return }
        let proposal = target.delegate?.dropInteraction(target, sessionDidUpdate: session).operation ?? .cancel
        if self.session === session {
            session.operation = proposal == .move && !session.allowsMoveOperation ? .forbidden : proposal
        }
    }

    private func end(_ operation: UIDropOperation) {
        guard let session else { return }
        self.session = nil
        Self.active = nil
        if let target = session.target { target.delegate?.dropInteraction(target, sessionDidExit: session) }
        complete(session, operation: operation)
    }

    private func complete(_ session: ViewDragSession, operation: UIDropOperation) {
        let visited = session.visited
        session.visited.removeAll()
        session.target = nil
        for target in visited { target.delegate?.dropInteraction(target, sessionDidEnd: session) }
        delegate?.dragInteraction(self, session: session, didEndWith: operation)
    }
}

@MainActor
final class ViewDragSession: NSObject, UIDragSession, UIDropSession {
    var listOrigins: [ObjectIdentifier: ListDragOrigin] = [:]
    weak var root: UIView?
    var items: [UIDragItem] = []
    var allowsMoveOperation = true
    let isRestrictedToDraggingApplication = true
    var localContext: Any?
    var localDragSession: (any UIDragSession)? { self }
    var progressIndicatorStyle: UIDropSessionProgressIndicatorStyle = .default
    var point: CGPoint
    private let origin: CGPoint
    var target: UIDropInteraction?
    var visited: [UIDropInteraction] = []
    var operation: UIDropOperation = .cancel
    var canLoad = false

    init(root: UIView, origin: CGPoint, event: GestureEvent) {
        self.root = root
        self.origin = origin
        point = CGPoint(x: origin.x + event.startLocation.x, y: origin.y + event.startLocation.y)
    }

    func update(_ event: GestureEvent) {
        point = CGPoint(x: origin.x + event.location.x, y: origin.y + event.location.y)
    }

    func location(in view: UIView?) -> CGPoint {
        guard let view else { return point }
        let origin = view.previewWindowOrigin
        return CGPoint(x: point.x - origin.x + view.bounds.minX, y: point.y - origin.y + view.bounds.minY)
    }

    func hasItemsConforming(toTypeIdentifiers typeIdentifiers: [String]) -> Bool {
        items.contains { item in typeIdentifiers.contains(where: item.itemProvider.hasItemConformingToTypeIdentifier) }
    }

    func canLoadObjects(ofClass aClass: any NSItemProviderReading.Type) -> Bool {
        items.contains { $0.itemProvider.canLoadObject(ofClass: aClass) }
    }

    func loadObjects<T: NSItemProviderReading>(ofClass: T.Type, completion: @escaping @MainActor ([T]) -> Void) -> Progress {
        guard canLoad else { completion([]); return completedProgress() }
        let providers = items.map(\.itemProvider).filter { $0.canLoadObject(ofClass: ofClass) }
        guard !providers.isEmpty else { completion([]); return completedProgress() }
        let progress = Progress(totalUnitCount: Int64(providers.count))
        var objects = [T?](repeating: nil, count: providers.count)
        var delivered: Set<Int> = []
        for (index, provider) in providers.enumerated() {
            provider.loadObject(ofClass: ofClass) { value, _ in
                guard delivered.insert(index).inserted else { return }
                objects[index] = value
                progress.completedUnitCount += 1
                if delivered.count == providers.count { completion(progress.isCancelled ? [] : objects.compactMap { $0 }) }
            }
        }
        return progress
    }
}

extension UIView {
    fileprivate func dropHit(at point: CGPoint, excluding excluded: Set<ObjectIdentifier>) -> UIView? {
        guard !isHidden, isUserInteractionEnabled, !excluded.contains(ObjectIdentifier(self)),
              CGRect(origin: previewWindowOrigin, size: bounds.size).contains(point) else { return nil }
        for child in subviews.reversed() {
            if let hit = child.dropHit(at: point, excluding: excluded) { return hit }
        }
        return self
    }
}
#endif
