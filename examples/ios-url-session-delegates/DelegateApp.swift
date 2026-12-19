import Dispatch
import Foundation
import SwiftUI

@main
struct DelegateApp: App {
    var body: some Scene {
        WindowGroup("URLSession delegates") { DelegateScreen() }
    }
}

private struct DelegateScreen: View {
    @StateObject private var checks = MainActor.assumeIsolated { DelegateChecks() }

    var body: some View {
        let checks = self.checks
        let (events, regression) = MainActor.assumeIsolated { (checks.events, checks.regression) }
        return VStack {
            HStack {
                Button("Stream") { Task { @MainActor in checks.start("stream") } }
                Button("Reject") { Task { @MainActor in checks.start("reject") } }
                Button("Cancel during body") { Task { @MainActor in checks.start("cancel") } }
                Button("Cancel before resume") { Task { @MainActor in checks.start("suspended") } }
            }
            HStack {
                Button("Empty") { Task { @MainActor in checks.start("empty") } }
                Button("Denied") { Task { @MainActor in checks.start("denied") } }
                Button("Timeout") { Task { @MainActor in checks.start("timeout") } }
                Button("Buffered") { Task { await checks.runBufferedRequests() } }
            }
            HStack {
                Button("Allow response") { Task { @MainActor in checks.allowResponse() } }
                Button("Cancel task") { Task { @MainActor in checks.cancelTask() } }
            }
            Text(events)
            Text(regression)
        }
    }
}

@MainActor
private final class DelegateChecks: ObservableObject {
    @Published var events = "Ready"
    @Published var regression = "Buffered requests ready"

    private var active: (URLSessionDataTask, OperationQueue, DelegateRecorder)?

    static func endpoint(_ path: String) -> URL {
        URL(string: "http://127.0.0.1:8150/\(path)")!
    }

    func start(_ path: String) {
        events = "Starting \(path)"
        let delegate = DelegateRecorder(path: path) { [weak self] events in
            Task { @MainActor in self?.events = events }
        }
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.underlyingQueue = delegate.queue
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = path == "timeout" ? 1.5 : 30
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: queue)
        let url = Self.endpoint(path)
        let task = session.dataTask(with: URLRequest(url: url))
        let otherTask = session.dataTask(with: url)
        precondition(task.taskIdentifier != otherTask.taskIdentifier && task != otherTask)
        precondition(task.originalRequest?.url == url && task.currentRequest?.url == url)
        precondition(task.state == .suspended && session.delegateQueue === queue)
        delegate.expected = task
        active = (task, queue, delegate)
        if path == "suspended" {
            queue.isSuspended = true
            task.cancel()
            task.cancel()
            task.resume()
            precondition(task.state == .canceling)
            events = "Cancellation queued"
        } else {
            task.resume()
            task.resume()
            precondition(task.state == .running)
        }
    }

    func allowResponse() {
        guard let (_, queue, recorder) = active else { return }
        queue.isSuspended = false
        queue.addOperation { recorder.allowResponse() }
    }

    func cancelTask() {
        active?.0.cancel()
        active?.0.cancel()
        active?.0.resume()
    }

    func runBufferedRequests() async {
        do {
            let (data, response) = try await URLSession.shared.data(from: Self.endpoint("buffered"))
            guard data == Data([0, 255, 1]), (response as? HTTPURLResponse)?.statusCode == 418 else {
                regression = "Async buffer mismatch"
                return
            }
            let delegate = DelegateRecorder(path: "unexpected") { _ in
                preconditionFailure("A task with a completion handler used the data delegate.")
            }
            let queue = OperationQueue()
            queue.maxConcurrentOperationCount = 1
            queue.underlyingQueue = delegate.queue
            let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: queue)
            let url = Self.endpoint("buffered")
            let worked = await withCheckedContinuation { continuation in
                session.dataTask(with: url) { data, response, error in
                    dispatchPrecondition(condition: .onQueue(delegate.queue))
                    precondition(OperationQueue.current === queue)
                    continuation.resume(returning: data == Data([0, 255, 1])
                        && (response as? HTTPURLResponse)?.statusCode == 418 && error == nil)
                }.resume()
            }
            regression = worked ? "Buffered requests passed" : "Completion buffer mismatch"
        } catch {
            regression = "Buffered request failed \((error as NSError).code)"
        }
    }
}

private final class DelegateRecorder: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "org.pilotclaw.fixture.url-session")
    weak var expected: URLSessionTask?

    private let path: String
    private let publish: @Sendable (String) -> Void
    private var disposition: (@Sendable (URLSession.ResponseDisposition) -> Void)?
    private var received = Data()
    private var events: [String] = []

    init(path: String, publish: @escaping @Sendable (String) -> Void) {
        self.path = path
        self.publish = publish
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        verifyQueueAndTask(session, dataTask)
        precondition(events.isEmpty && dataTask.response === response && dataTask.countOfBytesReceived == 0)
        let http = response as? HTTPURLResponse
        precondition(http?.statusCode == (path == "empty" ? 204 : 206))
        precondition(http?.value(forHTTPHeaderField: "x-FiXtUrE") == path)
        precondition(response.url?.lastPathComponent == path)
        record("headers")
        switch path {
        case "stream", "timeout":
            disposition = completionHandler
        case "reject":
            completionHandler(.cancel)
        default:
            completionHandler(.allow)
        }
    }

    func allowResponse() {
        let handler = disposition
        disposition = nil
        handler?(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        verifyQueueAndTask(session, dataTask)
        precondition(events.first == "headers" && !events.contains { $0.hasPrefix("done") })
        precondition(path == "stream" || path == "cancel")
        received.append(data)
        let prefix = Data([0, 255, 65])
        let complete = Data([0, 255, 65, 2, 128, 66])
        precondition(complete.starts(with: received))
        if received == prefix { record("first bytes") }
        if received == complete { record("all bytes") }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        verifyQueueAndTask(session, task)
        precondition(!events.contains { $0.hasPrefix("done") })
        precondition(task.state == .completed)
        precondition(task.countOfBytesReceived == received.count)
        let code = error.map { ($0 as NSError).code } ?? 0
        precondition(code == (task.error.map { ($0 as NSError).code } ?? 0))
        record("done \(code)")
    }

    private func verifyQueueAndTask(_ session: URLSession, _ task: URLSessionTask) {
        dispatchPrecondition(condition: .onQueue(queue))
        precondition(OperationQueue.current === session.delegateQueue && task === expected)
    }

    private func record(_ event: String) {
        events.append(event)
        publish(events.joined(separator: " | "))
    }
}
