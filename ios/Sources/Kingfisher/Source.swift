#if os(WASI)
import Foundation
import PilotClawRuntime

public protocol Resource: Sendable {
    var cacheKey: String { get }
    var downloadURL: URL { get }
}

extension URL: Resource {
    public var cacheKey: String { absoluteString }
    public var downloadURL: URL { self }
}

public protocol ImageDataProvider: Sendable {
    var cacheKey: String { get }
    var contentURL: URL? { get }
    func data(handler: @escaping @Sendable (Result<Data, any Error>) -> Void)
}

extension ImageDataProvider {
    public var contentURL: URL? { nil }
}

public struct RawImageDataProvider: ImageDataProvider {
    private let bytes: Data
    public let cacheKey: String

    public init(data: Data, cacheKey: String) {
        bytes = data
        self.cacheKey = cacheKey
    }

    public func data(handler: @escaping @Sendable (Result<Data, any Error>) -> Void) {
        handler(.success(bytes))
    }
}

public enum Source: Sendable, Hashable {
    case network(any Resource)
    case provider(any ImageDataProvider)

    private enum Identity: Hashable {
        case network(key: String, url: URL)
        case provider(key: String, url: URL?)
    }

    private var identity: Identity {
        switch self {
        case .network(let resource): .network(key: resource.cacheKey, url: resource.downloadURL)
        case .provider(let provider): .provider(key: provider.cacheKey, url: provider.contentURL)
        }
    }

    public var cacheKey: String {
        switch self {
        case .network(let resource): resource.cacheKey
        case .provider(let provider): provider.cacheKey
        }
    }

    public var url: URL? {
        switch self {
        case .network(let resource): resource.downloadURL
        case .provider(let provider): provider.contentURL
        }
    }

    public static func == (lhs: Source, rhs: Source) -> Bool { lhs.identity == rhs.identity }

    public func hash(into hasher: inout Hasher) { hasher.combine(identity) }

    @MainActor
    func load() async throws -> Data {
        switch self {
        case .network(let resource):
            try await PreviewHTTP.data(from: resource.downloadURL)
        case .provider(let provider):
            try await withCheckedThrowingContinuation { continuation in
                provider.data { result in continuation.resume(with: result) }
            }
        }
    }
}
#endif
