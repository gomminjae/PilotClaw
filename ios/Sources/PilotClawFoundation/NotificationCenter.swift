#if os(WASI)
@_spi(SwiftCorelibsFoundation) import Foundation

extension NotificationCenter {
    public func addObserver(
        forName name: Notification.Name?, object: Any?, queue: OperationQueue?,
        using block: @escaping @Sendable (Notification) -> Void
    ) -> any NSObjectProtocol {
        let observer = LegacyNotificationObserver(center: self, name: name, object: object, queue: queue, block: block)
        observer.registration = _addObserver(legacyNotificationChannel, object: nil, using: observer.receive)
        return observer.token
    }

    public func post(_ notification: Notification) {
        _post(legacyNotificationChannel, subject: nil, message: notification)
    }

    public func post(name: Notification.Name, object: Any?) {
        post(Notification(name: name, object: object))
    }

    public func post(name: Notification.Name, object: Any?, userInfo: [AnyHashable: Any]?) {
        post(Notification(name: name, object: object, userInfo: userInfo))
    }

    public func removeObserver(_ observer: Any) {
        removeObserver(observer, name: nil, object: nil)
    }

    public func removeObserver(_ observer: Any, name: Notification.Name?, object: Any?) {
        guard let observer = (observer as? LegacyNotificationToken)?.observer,
              observer.center === self,
              name == nil || observer.name == name,
              object == nil || observer.matchesObject(object),
              let registration = observer.registration else { return }
        observer.registration = nil
        // Foundation drops its callback while holding the registrar lock. Release
        // the observer and its user captures after that lock has been released.
        withExtendedLifetime(observer) { _removeObserver(registration) }
    }
}

// Foundation 6.4.3's typed routes carry concrete Swift messages and use qualified
// type names as keys. A separate key keeps their payload casts and API intact.
private let legacyNotificationChannel = "\0PilotClaw.Notification"

private final class LegacyNotificationToken: NSObject {
    weak var observer: LegacyNotificationObserver?
}

// All registrations and deliveries execute on the single WASI guest thread.
private final class LegacyNotificationObserver: @unchecked Sendable {
    weak var center: NotificationCenter?
    let name: Notification.Name?
    let token = LegacyNotificationToken()
    var registration: NotificationCenter._NotificationObserverToken?

    private let filtersObject: Bool
    private weak var object: AnyObject?
    private let queue: OperationQueue?
    private let block: @Sendable (Notification) -> Void

    init(
        center: NotificationCenter, name: Notification.Name?, object: Any?, queue: OperationQueue?,
        block: @escaping @Sendable (Notification) -> Void
    ) {
        self.center = center
        self.name = name
        filtersObject = object != nil
        self.object = object.map { $0 as AnyObject }
        self.queue = queue
        self.block = block
        token.observer = self
    }

    func matchesObject(_ candidate: Any?) -> Bool {
        guard let object, let candidate else { return false }
        return object === (candidate as AnyObject)
    }

    func receive(_ notification: Notification) {
        guard registration != nil,
              name == nil || name == notification.name,
              !filtersObject || matchesObject(notification.object) else { return }
        guard let queue else {
            block(notification)
            return
        }
        // The payload can contain arbitrary values. The queue shares this guest thread.
        nonisolated(unsafe) let notification = notification
        queue.deliverNotification { [weak self] in
            guard let self, registration != nil else { return }
            block(notification)
        }
    }
}
#endif
