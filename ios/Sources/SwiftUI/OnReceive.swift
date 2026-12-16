#if os(WASI)
import Combine
import PilotClawRuntime
import SwiftOpenUI

extension View {
    public func onReceive<Source: Publisher>(
        _ publisher: Source, perform action: @escaping (Source.Output) -> Void
    ) -> some View where Source.Failure == Never {
        OnReceiveView(content: self, publisher: publisher, action: action)
    }
}

protocol PreviewReceiveModifier {
    var subscribedContent: any View { get }
    @MainActor func request(in environment: EnvironmentValues) -> PreviewReceiveRequest
}

private struct OnReceiveView<Content: View, Source: Publisher>: View, PreviewReceiveModifier
    where Source.Failure == Never {
    let content: Content
    let publisher: Source
    let action: (Source.Output) -> Void

    var subscribedContent: any View { content }

    @MainActor
    func request(in environment: EnvironmentValues) -> PreviewReceiveRequest {
        PreviewReceiveRequest(publisher: publisher) { value in
            withPreviewEnvironment(environment) { action(value) }
        }
    }

    var body: Never { fatalError("OnReceiveView is a primitive view.") }
}

@MainActor
protocol PreviewReceiveConnection: AnyObject {
    func cancel()
}

@MainActor
struct PreviewReceiveRequest {
    let connect: @MainActor (_ previous: (any PreviewReceiveConnection)?, _ published: Bool) -> any PreviewReceiveConnection

    init<Source: Publisher>(publisher: Source, action: @escaping @MainActor (Source.Output) -> Void)
        where Source.Failure == Never {
        connect = { previous, published in
            let connection = previous as? PublisherConnection<Source> ?? PublisherConnection<Source>()
            connection.update(publisher, published: published, action: action)
            return connection
        }
    }
}

// The WASIp1 guest runs one job at a time on the browser's thread. Publisher
// values are carried to its main executor before running the view's callback.
private struct PublisherDelivery<Value>: @unchecked Sendable {
    let value: Value
}

@MainActor
private final class PublisherConnection<Source: Publisher>: PreviewReceiveConnection where Source.Failure == Never {
    private var publisher: Source?
    private var subscription: AnyCancellable?
    private var action: (@MainActor (Source.Output) -> Void)?
    private var connecting = false

    func update(_ next: Source, published: Bool, action: @escaping @MainActor (Source.Output) -> Void) {
        self.action = action
        if let publisher {
            let same = samePublisher(publisher, next)
            // Opaque publisher values have no equality contract. Reconnect on
            // a published view update, skipping unchanged background refreshes.
            if same ?? !published { return }
        }
        subscription?.cancel()
        publisher = next
        connecting = true
        subscription = next.sink { [weak self] value in
            let delivery = PublisherDelivery(value: value)
            if isOnPreviewMainExecutor(), MainActor.assumeIsolated({ [weak self] in
                guard let self else { return true }
                guard !connecting else { return false }
                self.action?(delivery.value)
                return true
            }) { return }
            Task { @MainActor [weak self] in
                self?.action?(delivery.value)
            }
        }
        connecting = false
    }

    func cancel() {
        action = nil
        subscription?.cancel()
        subscription = nil
        publisher = nil
    }

    private func samePublisher(_ previous: Source, _ next: Source) -> Bool? {
        if Source.self is AnyObject.Type { return (previous as AnyObject) === (next as AnyObject) }
        guard let comparable = previous as? any Equatable else { return nil }
        func matches<Value: Equatable>(_ value: Value) -> Bool {
            (next as? Value) == value
        }
        return matches(comparable)
    }
}
#endif
