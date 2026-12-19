#if os(WASI)
import Foundation
import OpenCombine
import PilotClawFoundation

extension NotificationCenter {
    public func publisher(for name: Notification.Name, object: AnyObject? = nil) -> Publisher {
        Publisher(center: self, name: name, object: object)
    }

    public struct Publisher: OpenCombine.Publisher, Equatable {
        public typealias Output = Notification
        public typealias Failure = Never

        public let center: NotificationCenter
        public let name: Notification.Name
        public let object: AnyObject?

        public init(center: NotificationCenter, name: Notification.Name, object: AnyObject? = nil) {
            self.center = center
            self.name = name
            self.object = object
        }

        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.center === rhs.center && lhs.name == rhs.name && lhs.object === rhs.object
        }

        public func receive<S: Subscriber>(subscriber: S) where S.Input == Notification, S.Failure == Never {
            subscriber.receive(subscription: NotificationSubscription(publisher: self, downstream: subscriber))
        }
    }
}

// A notification and any reentrant requests are delivered on the same WASI thread.
private final class NotificationSubscription<Downstream: Subscriber>: Subscription, @unchecked Sendable
    where Downstream.Input == Notification, Downstream.Failure == Never {
    private struct Connection {
        let publisher: NotificationCenter.Publisher
        let observer: any NSObjectProtocol
        let downstream: Downstream
    }

    private var connection: Connection?
    private var demand: Subscribers.Demand = .none

    init(publisher: NotificationCenter.Publisher, downstream: Downstream) {
        let observer = publisher.center.addObserver(forName: publisher.name, object: publisher.object, queue: nil) {
            [weak self] in self?.receive($0)
        }
        connection = Connection(publisher: publisher, observer: observer, downstream: downstream)
    }

    func request(_ demand: Subscribers.Demand) {
        guard connection != nil else { return }
        self.demand += demand
    }

    func cancel() {
        guard let connection else { return }
        self.connection = nil
        connection.publisher.center.removeObserver(connection.observer)
    }

    private func receive(_ notification: Notification) {
        guard let connection, demand > .none else { return }
        demand -= 1
        let more = connection.downstream.receive(notification)
        request(more)
    }

    deinit { cancel() }
}
#endif
