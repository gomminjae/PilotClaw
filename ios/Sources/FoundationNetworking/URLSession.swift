#if os(WASI)
import Foundation
import PilotClawFoundation
import PilotClawRuntime
import Synchronization

public typealias OperationQueue = PilotClawFoundation.OperationQueue

public final class URLSessionConfiguration: Sendable {
    // Foundation exposes arbitrary header values. The dictionary is copied under the lock,
    // and only string keys and values are used when constructing browser requests.
    fileprivate struct Settings: @unchecked Sendable {
        var requestTimeout: TimeInterval = 60
        var resourceTimeout: TimeInterval = 7 * 24 * 60 * 60
        var additionalHeaders: [AnyHashable: Any]?
        let ephemeral: Bool
    }

    private let storage: Mutex<Settings>

    fileprivate init(_ settings: Settings) {
        storage = Mutex(settings)
    }

    public static var `default`: URLSessionConfiguration { .init(Settings(ephemeral: false)) }
    public static var ephemeral: URLSessionConfiguration { .init(Settings(ephemeral: true)) }

    public var timeoutIntervalForRequest: TimeInterval {
        get { storage.withLock { $0.requestTimeout } }
        set { storage.withLock { $0.requestTimeout = newValue } }
    }

    public var timeoutIntervalForResource: TimeInterval {
        get { storage.withLock { $0.resourceTimeout } }
        set { storage.withLock { $0.resourceTimeout = newValue } }
    }

    public var httpAdditionalHeaders: [AnyHashable: Any]? {
        get { storage.withLock { $0.additionalHeaders } }
        set { storage.withLock { $0.additionalHeaders = newValue } }
    }

    fileprivate var settings: Settings { storage.withLock { $0 } }
}

public final class URLSession: NSObject, Sendable {
    public enum ResponseDisposition: Int, Sendable {
        case cancel
        case allow
        case becomeDownload
        case becomeStream
    }

    public static let shared = URLSession(configuration: .default)

    public let delegate: (any URLSessionDelegate)?
    public let delegateQueue: OperationQueue

    private let sessionConfiguration: URLSessionConfiguration
    private let nextTaskIdentifier = Mutex(1)

    public convenience init(configuration: URLSessionConfiguration) {
        self.init(configuration: configuration, delegate: nil, delegateQueue: nil)
    }

    public init(
        configuration: URLSessionConfiguration, delegate: (any URLSessionDelegate)?, delegateQueue queue: OperationQueue?
    ) {
        sessionConfiguration = URLSessionConfiguration(configuration.settings)
        self.delegate = delegate
        if let queue {
            delegateQueue = queue
        } else {
            let serialQueue = OperationQueue()
            serialQueue.maxConcurrentOperationCount = 1
            delegateQueue = serialQueue
        }
        super.init()
    }

    public var configuration: URLSessionConfiguration {
        URLSessionConfiguration(sessionConfiguration.settings)
    }

    public func data(from url: URL) async throws -> (Data, URLResponse) {
        try await data(for: URLRequest(url: url))
    }

    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        guard !Task.isCancelled else { throw URLError(.cancelled) }
        let transfer = try transfer(for: request)
        do {
            let (bytes, response) = try await PreviewHTTP.data(for: transfer)
            return (bytes, HTTPURLResponse(response))
        } catch is CancellationError {
            throw URLError(.cancelled)
        }
    }

    public func dataTask(with url: URL) -> URLSessionDataTask {
        dataTask(with: URLRequest(url: url))
    }

    public func dataTask(with request: URLRequest) -> URLSessionDataTask {
        makeDataTask(with: request, completion: nil)
    }

    public func dataTask(
        with url: URL, completionHandler: @escaping @Sendable (Data?, URLResponse?, (any Error)?) -> Void
    ) -> URLSessionDataTask {
        dataTask(with: URLRequest(url: url), completionHandler: completionHandler)
    }

    public func dataTask(
        with request: URLRequest, completionHandler: @escaping @Sendable (Data?, URLResponse?, (any Error)?) -> Void
    ) -> URLSessionDataTask {
        makeDataTask(with: request, completion: completionHandler)
    }

    private func makeDataTask(with request: URLRequest, completion: URLSessionTask.Completion?) -> URLSessionDataTask {
        let identifier = nextTaskIdentifier.withLock { next in
            let identifier = next
            next += 1
            return identifier
        }
        return URLSessionDataTask(session: self, identifier: identifier, request: request, completion: completion)
    }

    func transfer(for request: URLRequest) throws -> PreviewHTTP.Request {
        guard let url = request.url,
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            throw URLError(.unsupportedURL)
        }
        let settings = sessionConfiguration.settings
        var headers: [String: String] = [:]
        for (key, value) in settings.additionalHeaders ?? [:] {
            guard let name = key.base as? String, let value = value as? String else { continue }
            headers[name.lowercased()] = value
        }
        for (name, value) in request.allHTTPHeaderFields ?? [:] {
            headers[name.lowercased()] = value
        }
        return PreviewHTTP.Request(
            url: url, method: request.httpMethod, headers: headers.isEmpty ? nil : headers, body: request.httpBody,
            requestTimeout: Self.timeout(request.explicitTimeout ?? settings.requestTimeout, fallback: 60),
            resourceTimeout: Self.timeout(settings.resourceTimeout, fallback: 7 * 24 * 60 * 60),
            ephemeral: settings.ephemeral
        )
    }

    private static func timeout(_ seconds: TimeInterval, fallback: TimeInterval) -> TimeInterval {
        seconds.isFinite && seconds > 0 ? seconds : fallback
    }
}

extension HTTPURLResponse {
    convenience init(_ response: PreviewHTTP.Response) {
        self.init(url: response.url, statusCode: response.statusCode, headers: response.headers)
    }
}
#endif
