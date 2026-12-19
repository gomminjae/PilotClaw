#if os(WASI)
import Foundation
import PilotClawRuntime
import Synchronization

public class URLSessionTask: NSObject, @unchecked Sendable {
    public enum State: Int, Sendable {
        case running
        case suspended
        case canceling
        case completed
    }

    typealias Completion = @Sendable (Data?, URLResponse?, (any Error)?) -> Void

    private enum Phase {
        case suspended
        case running(Task<Void, Never>)
        case canceling(URLError)
        case completed
    }

    private struct Storage {
        var phase = Phase.suspended
        var session: URLSession?
        var completion: Completion?
        var response: URLResponse?
        var error: (any Error)?
        var bytesReceived: Int64 = 0
    }

    public let taskIdentifier: Int
    private let request: URLRequest
    private let storage: Mutex<Storage>

    init(session: URLSession, identifier: Int, request: URLRequest, completion: Completion?) {
        taskIdentifier = identifier
        self.request = request
        storage = Mutex(Storage(session: session, completion: completion))
        super.init()
    }

    public var originalRequest: URLRequest? { request }
    public var currentRequest: URLRequest? { request }
    public var response: URLResponse? { storage.withLock { $0.response } }
    public var error: (any Error)? { storage.withLock { $0.error } }
    public var countOfBytesReceived: Int64 { storage.withLock { $0.bytesReceived } }
    public var countOfBytesExpectedToReceive: Int64 { response?.expectedContentLength ?? -1 }

    public var state: State {
        storage.withLock {
            switch $0.phase {
            case .suspended: .suspended
            case .running: .running
            case .canceling: .canceling
            case .completed: .completed
            }
        }
    }

    public func resume() {
        storage.withLock { state in
            guard case .suspended = state.phase, let session = state.session else { return }
            let buffered = state.completion != nil
            state.phase = .running(Task { await self.run(in: session, buffered: buffered) })
        }
    }

    public func cancel() {
        terminate(with: URLError(.cancelled))
    }

    private func terminate(with error: URLError) {
        let canceled = storage.withLock { state -> (URLSession, Task<Void, Never>?)? in
            guard let session = state.session else { return nil }
            let work: Task<Void, Never>?
            switch state.phase {
            case .suspended: work = nil
            case .running(let running): work = running
            case .canceling, .completed: return nil
            }
            state.phase = .canceling(error)
            return (session, work)
        }
        guard let (session, work) = canceled else { return }
        work?.cancel()
        finish(in: session, error: error)
    }

    private func run(in session: URLSession, buffered: Bool) async {
        do {
            if buffered {
                let (bytes, response) = try await session.data(for: request)
                finish(in: session, bytes: bytes, response: response)
            } else {
                try await PreviewHTTP.stream(for: session.transfer(for: request)) { event, acknowledge in
                    self.receive(event, in: session, acknowledge: acknowledge)
                }
                finish(in: session)
            }
        } catch is CancellationError {
            finish(in: session, error: URLError(.cancelled))
        } catch {
            finish(in: session, error: error)
        }
    }

    private func receive(_ event: PreviewHTTP.Event, in session: URLSession, acknowledge: @escaping @Sendable () -> Void) {
        session.delegateQueue.addOperation {
            guard self.state == .running else { return }
            let dataTask = self as? URLSessionDataTask
            let delegate = session.delegate as? any URLSessionDataDelegate
            switch event {
            case .response(let metadata):
                let response = HTTPURLResponse(metadata)
                self.storage.withLock { $0.response = response }
                if let delegate, let dataTask {
                    let replied = Mutex(false)
                    delegate.urlSession(session, dataTask: dataTask, didReceive: response) { disposition in
                        // Ignore a stale or repeated reply after another disposition or cancellation.
                        guard replied.withLock({ value in
                            guard !value else { return false }
                            value = true
                            return true
                        }), self.state == .running else { return }
                        switch disposition {
                        case .allow: acknowledge()
                        case .cancel: self.cancel()
                        case .becomeDownload, .becomeStream: self.terminate(with: URLError(.unsupportedURL))
                        }
                    }
                    return
                }
            case .data(let bytes):
                self.storage.withLock { $0.bytesReceived += Int64(bytes.count) }
                if let delegate, let dataTask {
                    delegate.urlSession(session, dataTask: dataTask, didReceive: bytes)
                }
            }
            acknowledge()
        }
    }

    private func finish(
        in session: URLSession, bytes: Data? = nil, response: URLResponse? = nil, error: (any Error)? = nil
    ) {
        session.delegateQueue.addOperation {
            // Claim the terminal result on the same queue as response and body delivery.
            let result = self.storage.withLock { state -> (Completion?, (any Error)?)? in
                let finalError: (any Error)?
                switch state.phase {
                case .running:
                    finalError = error
                    if let response { state.response = response }
                    if let bytes { state.bytesReceived = Int64(bytes.count) }
                case .canceling(let error):
                    finalError = error
                case .suspended, .completed:
                    return nil
                }
                state.phase = .completed
                state.error = finalError
                state.session = nil
                let completion = state.completion
                state.completion = nil
                return (completion, finalError)
            }
            guard let (completion, finalError) = result else { return }
            if let completion {
                completion(finalError == nil ? bytes : nil, finalError == nil ? response : nil, finalError)
            } else if let delegate = session.delegate as? any URLSessionTaskDelegate {
                delegate.urlSession(session, task: self, didCompleteWithError: finalError)
            }
        }
    }
}

public final class URLSessionDataTask: URLSessionTask, @unchecked Sendable {}
#endif
