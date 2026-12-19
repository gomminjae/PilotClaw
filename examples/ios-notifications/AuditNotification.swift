import Foundation
import Combine
import Synchronization

@MainActor
enum AuditNotification {
    static let name = Notification.Name("org.example.preview-sample")
    static let otherName = Notification.Name("org.example.preview-unrelated")
    static let objectPayloadName = Notification.Name("org.example.preview-object-payload")
    static let source = AuditObject()

    static func send(_ message: String) {
        NotificationCenter.default.post(name: name, object: source, userInfo: ["message": message])
    }

    static func sendUnrelated() {
        NotificationCenter.default.post(name: name, object: NSObject(), userInfo: ["message": "wrong object"])
        NotificationCenter.default.post(name: otherName, object: source, userInfo: ["message": "wrong name"])
        NotificationCenter().post(name: name, object: source, userInfo: ["message": "wrong center"])
    }

    static func sendObjectPayload() {
        NotificationCenter.default.post(name: objectPayloadName, object: "Object payload")
    }

    static func verify() -> String {
        guard verifyLegacy() else { return "Observer filtering failed" }
        guard verifyReentrancy() else { return "Observer reentrancy and lifetime failed" }
        guard verifyPublisher() else { return "Publisher demand or cancellation failed" }
        if #available(iOS 26, *), !verifyTypedMessage() { return "Typed notification failed" }
        return "Observer and publisher semantics passed"
    }

    static func verifyLegacy() -> Bool {
        let center = NotificationCenter()
        let received = Mutex<[String]>([])
        let event = name
        let subject = source
        let token = center.addObserver(forName: event, object: subject, queue: nil) { notification in
            let message = notification.userInfo?["message"] as? String ?? "missing"
            let matches = notification.name == event && (notification.object as? AuditObject) === subject
            received.withLock { $0.append(matches ? message : "wrong payload") }
        }
        defer { center.removeObserver(token) }
        center.post(name: otherName, object: source, userInfo: ["message": "wrong name"])
        center.post(name: name, object: NSObject(), userInfo: ["message": "wrong object"])
        center.post(name: name, object: source, userInfo: ["message": "first"])
        #if os(WASI)
        // The preview applies the open-source Foundation removal filters to block tokens.
        center.removeObserver(token, name: otherName, object: nil)
        center.removeObserver(token, name: name, object: NSObject())
        #endif
        center.post(name: name, object: source, userInfo: ["message": "second"])
        center.removeObserver(token)
        center.post(name: name, object: source, userInfo: ["message": "removed"])
        return received.withLock { $0 == ["first", "second"] }
    }

    static func verifyReentrancy() -> Bool {
        let center = NotificationCenter()
        let events = Mutex<[String]>([])
        let handle = ObserverHandle()
        let wildcard = center.addObserver(forName: nil, object: source, queue: nil) { note in
            events.withLock { $0.append(note.name.rawValue) }
        }
        #if os(WASI)
        NotificationCenter().removeObserver(wildcard)
        center.removeObserver(wildcard, name: name, object: source)
        #endif

        let subject = source
        let event = name
        handle.token = center.addObserver(forName: event, object: subject, queue: nil) { _ in
            events.withLock { $0.append("outer") }
            if let token = handle.token { center.removeObserver(token) }
            center.post(name: event, object: subject)
        }
        center.post(Notification(name: name, object: subject))
        center.post(Notification(name: otherName, object: subject))
        center.post(name: name, object: nil)
        center.removeObserver(wildcard, name: nil, object: subject)
        center.post(name: name, object: subject)
        guard events.withLock({ $0.sorted() }) == [name.rawValue, name.rawValue, otherName.rawValue, "outer"].sorted()
        else { return false }

        var captured: AuditObject? = AuditObject()
        weak let weakCapture = captured
        // The center keeps an observer registered even when its caller discards the token.
        _ = center.addObserver(forName: otherName, object: nil, queue: nil) { [capture = captured!] _ in
            withExtendedLifetime(capture) { events.withLock { $0.append("discarded token") } }
        }
        captured = nil
        center.post(name: otherName, object: nil)
        guard weakCapture != nil, events.withLock({ $0.last }) == "discarded token" else { return false }

        var removed: AuditObject? = AuditObject()
        weak let weakRemoved = removed
        let removable = center.addObserver(forName: name, object: nil, queue: nil) { [capture = removed!] _ in
            withExtendedLifetime(capture) {}
        }
        removed = nil
        guard weakRemoved != nil else { return false }
        center.removeObserver(removable)
        guard weakRemoved == nil else { return false }

        #if os(WASI)
        var temporary: NotificationCenter? = NotificationCenter()
        weak let weakCenter = temporary
        let capture = AuditObject()
        weak let weakTemporaryToken: AnyObject? = temporary!.addObserver(forName: nil, object: nil, queue: nil) { _ in
            withExtendedLifetime(capture) {}
        } as AnyObject
        guard weakTemporaryToken != nil else { return false }
        temporary = nil
        guard weakCenter == nil, weakTemporaryToken == nil else { return false }
        #endif
        return true
    }

    static func verifyPublisher() -> Bool {
        let center = NotificationCenter()
        let sender = NSObject()
        let publisher: NotificationCenter.Publisher = center.publisher(for: name, object: sender)
        let first = DemandProbe()
        let second = DemandProbe()
        first.onValue = { value in
            if value == 1 {
                // The in-flight value uses the last unit of demand. It is replenished on return.
                center.post(name: name, object: sender, userInfo: ["value": 99])
                return .max(1)
            }
            if value == 2 { first.cancel() }
            return .none
        }
        defer {
            first.onValue = nil
            first.cancel()
            second.cancel()
        }
        publisher.subscribe(first)
        publisher.subscribe(second)
        func post(_ value: Int) {
            center.post(name: name, object: sender, userInfo: ["value": value])
        }
        post(0)
        first.subscription?.request(.max(1))
        center.post(name: name, object: NSObject(), userInfo: ["value": -1])
        post(1)
        post(2)
        post(3)
        second.subscription?.request(.unlimited)
        post(4)
        post(5)
        var sinkValues: [Int] = []
        var sink: AnyCancellable? = publisher.sink { note in
            if let value = note.userInfo?["value"] as? Int { sinkValues.append(value) }
        }
        post(6)
        withExtendedLifetime(sink) {}
        sink = nil
        post(7)
        return first.values == [1, 2] && second.values == [4, 5, 6, 7] && sinkValues == [6]
            && !first.completed && !second.completed
    }

    static func verifyQueues() async -> Bool {
        let center = NotificationCenter()
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let events = Mutex<[String]>([])
        let event = name
        let custom = center.addObserver(forName: event, object: nil, queue: queue) { note in
            events.withLock { $0.append(OperationQueue.current === queue ? "custom" : "wrong queue") }
            if note.userInfo == nil {
                center.post(name: event, object: nil, userInfo: ["nested": true])
            }
        }
        center.post(name: event, object: nil)
        center.removeObserver(custom)
        guard events.withLock({ $0 }) == ["custom", "custom"] else { return false }

        let main = center.addObserver(forName: event, object: nil, queue: .main) { _ in
            events.withLock { $0.append(OperationQueue.current === OperationQueue.main ? "main" : "wrong queue") }
        }
        center.post(name: event, object: nil)
        defer { center.removeObserver(main) }
        guard events.withLock({ $0 }) == ["custom", "custom", "main"] else { return false }
        await Task.detached { center.post(name: event, object: nil) }.value

        // The WASI guest can return from post before the main executor can run.
        // Let the main queue drain the observer before reading the result.
        await withCheckedContinuation { continuation in
            OperationQueue.main.addOperation { continuation.resume() }
        }
        guard events.withLock({ $0 }) == ["custom", "custom", "main", "main"] else { return false }

        #if os(WASI)
        // Waiting on a suspended queue blocks a native post. WASI defers the callback.
        let delayed = OperationQueue()
        let delayedEvents = Mutex<[String]>([])
        delayed.isSuspended = true
        delayed.addOperation { delayedEvents.withLock { $0.append("earlier operation") } }
        let cancelled = center.addObserver(forName: event, object: nil, queue: delayed) { _ in
            delayedEvents.withLock { $0.append("removed observer") }
        }
        let pending = center.addObserver(forName: event, object: nil, queue: delayed) { _ in
            delayedEvents.withLock { $0.append(OperationQueue.current === delayed ? "queued observer" : "wrong queue") }
        }
        defer { center.removeObserver(pending) }
        center.post(name: event, object: nil)
        guard delayedEvents.withLock({ $0.isEmpty }) else { return false }
        center.removeObserver(cancelled)
        delayed.isSuspended = false
        await withCheckedContinuation { continuation in
            delayed.addOperation { continuation.resume() }
        }
        guard delayedEvents.withLock({ $0 }) == ["earlier operation", "queued observer"] else { return false }
        #endif
        return true
    }

    @available(iOS 26, *)
    static func verifyTypedMessage() -> Bool {
        let center = NotificationCenter()
        var typed = 0
        let subject = AuditObject()
        let message = center.addObserver(of: subject, for: TypedEvent.self) { @MainActor event in typed += event.value }
        let legacy = Mutex(0)
        let token = center.addObserver(forName: name, object: nil, queue: nil) { _ in legacy.withLock { $0 += 1 } }
        center.post(TypedEvent(value: 7), subject: subject)
        center.removeObserver(message)
        center.post(TypedEvent(value: 1), subject: subject)
        center.post(name: name, object: subject)
        center.removeObserver(token)
        return typed == 7 && legacy.withLock { $0 == 1 }
    }
}

@available(iOS 26, *)
private struct TypedEvent: NotificationCenter.MainActorMessage {
    typealias Subject = AuditObject
    let value: Int
}

final class AuditObject: NSObject, @unchecked Sendable {}

// Only the synchronous test caller and its nil-queue callback use this handle.
private final class ObserverHandle: @unchecked Sendable {
    var token: (any NSObjectProtocol)?
}

private final class DemandProbe: Subscriber {
    var subscription: (any Subscription)?
    var values: [Int] = []
    var completed = false
    var onValue: ((Int) -> Subscribers.Demand)?

    func receive(subscription: any Subscription) { self.subscription = subscription }

    func receive(_ input: Notification) -> Subscribers.Demand {
        guard let value = input.userInfo?["value"] as? Int else { return .none }
        values.append(value)
        return onValue?(value) ?? .none
    }

    func receive(completion: Subscribers.Completion<Never>) { completed = true }

    func cancel() {
        subscription?.cancel()
        subscription = nil
    }
}
